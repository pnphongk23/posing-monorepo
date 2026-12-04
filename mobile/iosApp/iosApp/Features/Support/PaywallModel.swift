import Combine
import Foundation

/// Narrow seam over the native RevenueCat owner, so the paywall and its tests never touch
/// StoreKit/RevenueCat directly. Mirrors the KMP `PurchaseGateway` contract.
@MainActor
protocol PurchaseGateway: AnyObject {
    var snapshot: PurchaseSnapshot { get }
    /// The gateway owns the entitlement. The paywall mirrors these pushes instead of keeping a
    /// private copy of access it may no longer be able to justify.
    var snapshots: AnyPublisher<PurchaseSnapshot, Never> { get }
    func loadOffering() async -> PurchaseSnapshot
    func purchase(packageID: String) async -> PurchaseSnapshot
    func restore() async -> PurchaseSnapshot
}

/// The store's offering, read once and shared: a paywall opened after launch finds the prices already there
/// instead of painting "Price unavailable" for a read that is on its way.
///
/// Prices are a **store** fact, not account state, so this cache survives sign-in and sign-out — the same
/// rule `PaywallModel` already follows for its own `plans`. It is owned by the purchases layer (`shared`)
/// and injected in tests, where a fresh holder keeps one test's offering out of the next one's.
@MainActor
final class OfferingPrefetcher {
    static let shared = OfferingPrefetcher()

    private var cached: PurchaseSnapshot?
    private var inFlight: Task<PurchaseSnapshot?, Never>?

    init() {}

    /// The last usable offering, if one has been read. `nil` until a read brought prices.
    var snapshot: PurchaseSnapshot? { cached }
    var isPrefetching: Bool { inFlight != nil }

    /// Starts the read without waiting for it: launch kicks this and moves on. A second call while one is
    /// running (or after a usable answer) does nothing, so the app never asks the store twice.
    func prefetch(using gateway: any PurchaseGateway) {
        guard cached == nil, inFlight == nil else { return }
        inFlight = Task { [weak self, gateway] in
            let snapshot = await gateway.loadOffering()
            self?.finish(snapshot)
            return snapshot
        }
    }

    /// The offering for a paywall starting now: what the prefetch already holds, the read that is already
    /// running (joined, not repeated), or — only when there is nothing to join — one fresh read.
    func offering(using gateway: any PurchaseGateway) async -> PurchaseSnapshot {
        if let cached { return cached }
        if let inFlight {
            if let joined = await inFlight.value { return joined }
            return await gateway.loadOffering()
        }
        prefetch(using: gateway)
        if let inFlight, let joined = await inFlight.value { return joined }
        return await gateway.loadOffering()
    }

    /// A snapshot without products is not an answer to keep: the next paywall reads again.
    private func finish(_ snapshot: PurchaseSnapshot) {
        inFlight = nil
        guard !snapshot.products.isEmpty else { return }
        cached = snapshot
    }
}

/// DEC-008 package mapping for the paywall. Which package is the annual highlight is code-owned;
/// price and period come from the offering through the gateway. Packages are identified by package
/// type, never by a store product id, so the ids can change in App Store Connect alone.
enum PaywallPlanCatalog {
    static func isAnnual(_ product: PurchaseProduct) -> Bool {
        product.packageType == .annual
    }

    static func label(for product: PurchaseProduct) -> String {
        switch product.packageType {
        case .annual: return "Yearly"
        case .monthly: return "Monthly"
        case .other: return "Premium"
        }
    }

    static func periodLabel(for product: PurchaseProduct) -> String {
        product.period ?? (isAnnual(product) ? "year" : "month")
    }

    static func termsLine(for product: PurchaseProduct) -> String {
        isAnnual(product)
            ? "Billed today. Auto-renews yearly until you cancel."
            : "Billed today. Auto-renews monthly until you cancel."
    }

    static func summaryLine(for product: PurchaseProduct) -> String {
        let cadence = isAnnual(product) ? "yearly" : "monthly"
        return "\(product.localizedPrice) billed today. Auto-renews \(cadence) until you cancel."
    }

    /// Annual first (the highlighted package), then the comparison anchor. Other package types are
    /// dropped so a misconfigured offering cannot render a plan this build does not sell.
    static func ordered(_ products: [PurchaseProduct]) -> [PurchaseProduct] {
        products
            .filter { $0.packageType != .other }
            .sorted { lhs, rhs in
                if lhs.packageType != rhs.packageType { return isAnnual(lhs) }
                return lhs.identifier < rhs.identifier
            }
    }
}

/// Money read out of a store-localized price string (`PurchaseProduct.localizedPrice`).
///
/// The board's plan copy ("$3.33 per month, billed $39.99 yearly", "Save 44%") is derived from the
/// real RevenueCat packages, never typed in. `localizedPrice` is a *formatted string* in the store's
/// price locale, not a number, so the digits, the decimal separator and the currency symbol are
/// read back out of it; anything that does not parse yields no derived copy instead of a wrong one.
enum PaywallMoney {
    /// How one localized price string is laid out: `$39.99` and `39,99 €` are the same amount with a
    /// different symbol, separator and side.
    struct Style: Equatable {
        let prefix: String
        let suffix: String
        let decimalSeparator: Character?
        let groupingSeparator: Character?
        let groupingSize: Int
        let fractionDigits: Int
    }

    /// Digits, the separators that group or split them, and the currency marks around them.
    private struct Scan {
        let prefix: String
        let suffix: String
        /// Digit runs in order, split at every separator: `999.000` → ["999", "000"].
        let segments: [String]
        /// Separator characters that sat between the first and the last digit.
        let separators: [Character]

        var digits: String { segments.joined() }
        var trailingDigits: Int { segments.last?.count ?? 0 }
    }

    private static let separators: Set<Character> = [".", ",", "'", " ", "\u{00A0}", "\u{202F}", "\u{066B}", "\u{066C}"]

    private static func scan(_ localizedPrice: String) -> Scan? {
        let characters = Array(localizedPrice)
        guard let first = characters.firstIndex(where: \.isNumber),
              let last = characters.lastIndex(where: \.isNumber) else { return nil }
        let prefix = String(characters[..<first])
        let suffix = String(characters[(last + 1)...])
        var segments: [String] = []
        var separatorsSeen: [Character] = []
        var current = ""
        for character in characters[first...last] {
            if character.isNumber {
                current.append(character)
            } else if PaywallMoney.separators.contains(character) {
                segments.append(current)
                current = ""
                separatorsSeen.append(character)
            }
        }
        segments.append(current)
        return Scan(prefix: prefix, suffix: suffix, segments: segments, separators: separatorsSeen)
    }

    /// The last separator is the decimal mark only when one or two digits follow it: `39.99` is
    /// thirty-nine ninety-nine, `1,234` is one thousand two hundred thirty-four.
    static func style(of localizedPrice: String) -> Style? {
        guard let scan = scan(localizedPrice), !scan.digits.isEmpty else { return nil }
        let usesDecimalSeparator = (1...2).contains(scan.trailingDigits) && !scan.separators.isEmpty
        let decimalSeparator = usesDecimalSeparator ? scan.separators.last : nil
        let groupingSeparator = scan.separators.first { $0 != decimalSeparator }
        return Style(
            prefix: scan.prefix,
            suffix: scan.suffix,
            decimalSeparator: decimalSeparator,
            groupingSeparator: groupingSeparator,
            groupingSize: groupingSize(in: scan, decimalSeparator: decimalSeparator),
            fractionDigits: usesDecimalSeparator ? scan.trailingDigits : 0
        )
    }

    /// Digit count of the last group before the decimal mark (`999.000` → 3, `1.234,56` → 3), so
    /// re-formatting keeps the store's own grouping.
    private static func groupingSize(in scan: Scan, decimalSeparator: Character?) -> Int {
        guard let last = scan.segments.last else { return 3 }
        guard decimalSeparator != nil, scan.segments.count >= 2 else { return last.count }
        return scan.segments[scan.segments.count - 2].count
    }

    static func amount(from localizedPrice: String) -> Decimal? {
        guard let scan = scan(localizedPrice), !scan.digits.isEmpty else { return nil }
        let style = style(of: localizedPrice)
        var normalized = scan.digits
        if let fractionDigits = style?.fractionDigits, fractionDigits > 0, normalized.count > fractionDigits {
            let split = normalized.index(normalized.endIndex, offsetBy: -fractionDigits)
            normalized = String(normalized[..<split]) + "." + String(normalized[split...])
        }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Formats `value` the way the store formatted `sample`, so a derived per-month figure keeps the
    /// price's symbol, separator and fraction digits.
    static func formatted(_ value: Decimal, like sample: String) -> String? {
        guard let style = style(of: sample) else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = style.fractionDigits
        formatter.maximumFractionDigits = style.fractionDigits
        if let decimalSeparator = style.decimalSeparator { formatter.decimalSeparator = String(decimalSeparator) }
        if let groupingSeparator = style.groupingSeparator {
            formatter.usesGroupingSeparator = true
            formatter.groupingSeparator = String(groupingSeparator)
            formatter.groupingSize = style.groupingSize
            formatter.secondaryGroupingSize = style.groupingSize
        } else {
            formatter.usesGroupingSeparator = false
        }
        guard let number = formatter.string(from: NSDecimalNumber(decimal: value)) else { return nil }
        return style.prefix + number + style.suffix
    }

    /// The annual package's price expressed per month, in the price's own format.
    static func perMonth(annualTotal: Decimal, like sample: String) -> String? {
        guard annualTotal > 0 else { return nil }
        return formatted(annualTotal / 12, like: sample)
    }

    /// Whole-percent saving of the annual package over twelve monthly payments, rounded to the
    /// nearest percent. `nil` when the offering cannot support the claim (a monthly package that is
    /// not actually dearer, unparsable prices), because the badge is a promise about the price.
    static func savingsPercent(annualTotal: Decimal, monthlyTotal: Decimal) -> Int? {
        guard annualTotal > 0, monthlyTotal > 0 else { return nil }
        let yearlyAtMonthlyRate = monthlyTotal * 12
        guard yearlyAtMonthlyRate > annualTotal else { return nil }
        let saved = (yearlyAtMonthlyRate - annualTotal) / yearlyAtMonthlyRate
        let percent = NSDecimalNumber(decimal: saved).doubleValue * 100
        let rounded = Int(percent.rounded())
        return (1...95).contains(rounded) ? rounded : nil
    }
}

/// The plan-card copy the boards ask for, derived from the loaded offering.
///
/// Premium unlocks one thing — capturing with the full pose camera (owner decision B5) — so the
/// benefit line and every plan detail stay inside that claim. Prices, the per-month breakdown and
/// the saving badge all come from the store packages; when they cannot be derived the copy degrades
/// to a billing statement rather than inventing a number.
enum PaywallPlanCopy {
    static let benefit = "Turn any photo into a pose skeleton"
    static let autoRenewCaption = "Renews automatically until you cancel in Apple ID settings."
    /// Monthly card's billing statement, store-derived: App Store 3.1.2 wants the amount *and* the
    /// period on the card, exactly as the Yearly card's "… per month, billed {price} yearly" does.
    /// Placeholders (no price readable yet) carry their own "Price unavailable" detail instead.
    static func monthlyDetail(for product: PurchaseProduct) -> String {
        "Billed \(product.localizedPrice) monthly"
    }

    /// The two headline fragments, in draw order: Premium is about turning a photo into a pose, so the
    /// headline says exactly that and nothing about the camera.
    static let headlineLines = ["Turn any photo", "into a pose"]
    /// The CTA of `12-paywall-create`; the purchase itself is named by the plan the user selected.
    static let purchaseCTA = "Continue"
    static let premiumActiveCTA = "Premium is active"

    /// One line of the benefits block, verbatim from `12-paywall-create`. No line may call anything
    /// "free" except the camera, which is the one thing that stays free, and none may promise
    /// "unlimited": Create has a monthly allowance.
    struct Step: Equatable, Identifiable {
        let id: Int
        let title: String
        /// The benefit the paywall is about; it keeps the `paywall.benefit` accessibility id.
        let isPremium: Bool
    }

    static let steps: [Step] = [
        Step(id: 1, title: "Turn any photo into a pose skeleton", isPremium: true),
        Step(id: 2, title: "20 new poses every month", isPremium: false),
        Step(id: 3, title: "Poses you made stay yours", isPremium: false),
        Step(id: 4, title: "Camera stays free", isPremium: false),
    ]

    static func savingsBadge(annual: PurchaseProduct, monthly: PurchaseProduct?) -> String? {
        guard let monthly,
              let annualTotal = PaywallMoney.amount(from: annual.localizedPrice),
              let monthlyTotal = PaywallMoney.amount(from: monthly.localizedPrice),
              let percent = PaywallMoney.savingsPercent(annualTotal: annualTotal, monthlyTotal: monthlyTotal)
        else { return nil }
        return "Save \(percent)%"
    }

    /// "$3.33 per month, billed $39.99 yearly" — both figures read out of the annual package.
    static func annualDetail(for product: PurchaseProduct) -> String {
        let cadence = PaywallPlanCatalog.periodLabel(for: product) + "ly"
        guard let total = PaywallMoney.amount(from: product.localizedPrice),
              let perMonth = PaywallMoney.perMonth(annualTotal: total, like: product.localizedPrice)
        else { return "Billed \(cadence)" }
        return "\(perMonth) per month, billed \(product.localizedPrice) \(cadence)"
    }

    static func detail(for product: PurchaseProduct) -> String {
        PaywallPlanCatalog.isAnnual(product)
            ? annualDetail(for: product)
            : monthlyDetail(for: product)
    }

    /// One plan card's rendered copy, computed once so the view and the tests read the same strings.
    struct Plan: Equatable, Identifiable {
        let id: String
        let title: String
        let badge: String?
        let detail: String
        let price: String
        let isSelected: Bool
        /// The package type, so the card's accessibility id follows the plan and not its label.
        let isAnnual: Bool
        let accessibilityLabel: String
    }

    static func plan(_ product: PurchaseProduct, monthly: PurchaseProduct?, isSelected: Bool) -> Plan {
        let title = PaywallPlanCatalog.label(for: product)
        let isAnnual = PaywallPlanCatalog.isAnnual(product)
        let badge = isAnnual ? savingsBadge(annual: product, monthly: monthly) : nil
        let detail = detail(for: product)
        let price = product.localizedPrice
        let selection = isSelected ? "selected" : "not selected"
        let badgePart = badge.map { ", \($0)" } ?? ""
        return Plan(
            id: product.identifier,
            title: title,
            badge: badge,
            detail: detail,
            price: price,
            isSelected: isSelected,
            isAnnual: isAnnual,
            accessibilityLabel: "\(title) plan, \(selection)\(badgePart). \(detail). \(PaywallPlanCatalog.summaryLine(for: product))"
        )
    }

    /// The plan rows shown before the offering can be read (signed out, offline, loading): the two
    /// packages this build sells, with the price honestly marked as not available yet.
    static func placeholderPlans(detail: String) -> [Plan] {
        [
            Plan(id: "placeholder.annual", title: "Yearly", badge: nil, detail: detail,
                 price: "—", isSelected: true, isAnnual: true,
                 accessibilityLabel: "Yearly plan, \(detail)"),
            Plan(id: "placeholder.monthly", title: "Monthly", badge: nil, detail: detail,
                 price: "—", isSelected: false, isAnnual: false,
                 accessibilityLabel: "Monthly plan, \(detail)"),
        ]
    }

    static let offlinePlaceholders = placeholderPlans(detail: "Price unavailable offline")
    /// The prices are read before sign-in, so "shown after you sign in" is no longer true: when the
    /// offering cannot be read the card says exactly that and nothing about the account step.
    static let priceUnavailablePlaceholders = placeholderPlans(detail: "Price unavailable")
}

/// Paywall presentation state.
///
/// One owner: the real offering/purchase through `PurchaseGateway`. A purchase and a restore need no
/// account (App Review 5.1.1(v)): a guest buys on RevenueCat's anonymous customer, and an account is
/// an optional step that makes Premium follow the user to other devices.
@MainActor
final class PaywallModel: ObservableObject, SessionScoped {
    enum Phase: Equatable {
        case loadingPlans
        case ready
        /// Retryable: the SDK is unconfigured or the offering is unavailable. Never fabricate plans.
        case unavailable(String)
        case processing
        case purchaseCancelled
        case purchaseFailed
        case entitled
    }

    @Published private(set) var phase: Phase = .loadingPlans
    @Published private(set) var plans: [PurchaseProduct] = []
    @Published private(set) var selectedProductID: String?
    @Published private(set) var isSignedIn = false
    @Published private(set) var isAuthenticating = false
    @Published private(set) var authError: String?
    /// Which provider the last attempt used, so a failure can name it (board 11-15).
    @Published private(set) var authProvider: PaywallSignInOption?
    /// The store failure kind behind the last settled snapshot: the error card's copy is chosen from
    /// the real failure, never from a generic string.
    @Published private(set) var failure: PurchaseFailure?
    /// Which operation produced the last settled snapshot. A failed purchase asks for "Try again"
    /// on the primary CTA; a failed restore keeps "Subscribe" and retries inline (boards 11-08/09).
    @Published private(set) var lastOperation: Operation?
    /// Live connectivity. Board 11-11's offline state is the network path, not a parsed error.
    @Published private(set) var isOffline: Bool

    enum Operation: Equatable {
        case purchase
        case restore
    }

    private let gateway: any PurchaseGateway
    /// Where a paywall's prices come from: the launch read when it has them, the one in flight when it is
    /// still going, and a read of its own only when neither exists.
    private let offerings: OfferingPrefetcher
    private let boundary: SessionBoundary
    private let signInAction: SignInAction
    /// The Apple handoff is the same `AppleSignInAction` the Account sheet's `AppleSignInModel`
    /// wraps — one provider seam, one API call, one error-copy mapping. The paywall adds no second
    /// Apple implementation; it only decides what a resolved attempt means for its phase.
    private let appleSignInAction: AppleSignInAction
    private let connectivity: ConnectivityReporting
    private let analytics: PaywallAnalyticsSink
    private let accountsAvailable: () -> Bool
    private let invite: PostPurchaseInvite
    private let scope: SessionScope
    private var hasStarted = false
    /// One presentation, one `paywall_view`: a re-entrant `start()` cannot double-count the funnel.
    private var hasEmittedView = false
    private var hasNotedDismissal = false
    /// Where this presentation came from. Owned by the model so every event carries it instead of
    /// each call site inventing one; the two triggers are `.createPose` and `.settings`.
    var trigger: PaywallTrigger = .createPose
    private var connectivityCancellable: AnyCancellable?
    /// Bumped on every session change so a result that crosses a sign-out or account switch is
    /// dropped instead of being painted into the paywall.
    ///
    /// This is not the session subscription: it also guards gateway pushes (a delegate update, a
    /// purchase from another surface), which no session event announces, so it stays local to the model.
    private var sessionEpoch: UInt64 = 0
    private var snapshotCancellable: AnyCancellable?
    /// The operation that currently owns the busy phase. A token, not a flag, so a superseded
    /// purchase resolving during a newer restore cannot release the restore's claim.
    private var activeOperation: UInt64?
    private var operationCounter: UInt64 = 0
    /// Offering reads this presentation is waiting on. While one runs it decides the phase; once it
    /// ends without settling (a transient provider answer), the gateway's own pushes decide instead.
    private var offeringReadsInFlight = 0
    /// The newest settled push that arrived while an offering read was running.
    private var deferredPush: PurchaseSnapshot?
    private let syncTracker: EntitlementSyncTracker

    init(
        gateway: any PurchaseGateway = RevenueCatAdapter.shared,
        offerings: OfferingPrefetcher = OfferingPrefetcher(),
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        signInAction: SignInAction = SignInAction(),
        appleSignInAction: AppleSignInAction = AppleSignInAction(),
        connectivity: ConnectivityReporting = NetworkConnectivityMonitor.shared,
        analytics: @escaping PaywallAnalyticsSink = PaywallAnalytics.production,
        accountsAvailable: @escaping () -> Bool = { AppConfig.shared.isAccountFeatureEnabled },
        invite: PostPurchaseInvite = .shared,
        syncTracker: EntitlementSyncTracker = .shared
    ) {
        self.syncTracker = syncTracker
        self.gateway = gateway
        self.offerings = offerings
        self.boundary = boundary
        self.signInAction = signInAction
        self.appleSignInAction = appleSignInAction
        self.connectivity = connectivity
        self.analytics = analytics
        self.accountsAvailable = accountsAvailable
        self.invite = invite
        self.isOffline = connectivity.isOffline
        self.scope = SessionScope.of(boundary)
        observeGateway()
        observeConnectivity()
    }

    var selectedPlan: PurchaseProduct? {
        plans.first { $0.identifier == selectedProductID }
    }

    var isBusy: Bool { phase == .processing }

    /// Board 11-01: one primary action per state, labelled with what the tap does. The unbuyable
    /// build keeps its existing "Plans unavailable" wording: the CTA is disabled there and the
    /// error card beside it carries the retry.
    var ctaTitle: String {
        switch phase {
        case .purchaseFailed where lastOperation == .purchase: return "Try again"
        case .unavailable: return "Plans unavailable"
        case .entitled: return PaywallPlanCopy.premiumActiveCTA
        default: return PaywallPlanCopy.purchaseCTA
        }
    }

    /// The line above the CTA (handoff §6): the selected plan and today's charge used to live here.
    /// It was removed in build 21 — the amount and the period belong on the plan cards (App Store
    /// 3.1.2), and the dock's height belongs to the cards above it — so nothing on this surface
    /// restates a price a card already carries.
    /// The CTA is always on screen — a state without a usable action still shows the action that is
    /// coming — and is disabled rather than hidden (boards 11-10/11-11).
    var isCTAEnabled: Bool {
        guard !isBusy, !isOffline else { return false }
        switch phase {
        case .ready, .purchaseCancelled, .purchaseFailed: return selectedPlan != nil
        case .loadingPlans, .processing, .unavailable, .entitled: return false
        }
    }

    /// One line of helper copy above a disabled CTA that says why it cannot be tapped yet.
    var ctaHelper: String? {
        if isOffline { return "Connect to the internet to subscribe." }
        switch phase {
        case .loadingPlans: return "Subscribe turns on when plans load."
        default: return nil
        }
    }

    /// Truthful identity line above the CTA. The account payload carries no email address, so the
    /// paywall never prints one: it states what is actually true, that Premium follows the account.
    static let signedInLine = "Signed in. Premium follows your account."
    /// For someone who already pays through an account: a guest buys without one, so this is a link to
    /// the sign-in sheet, never a step in front of the purchase.
    static let optionalSignInTitle = "Already Premium? Sign in"

    /// Whether the paywall offers the optional account step: a guest, and only where accounts exist.
    var offersOptionalSignIn: Bool { !isSignedIn && accountsAvailable() }

    /// The account line above the CTA: only a fact about a signed-in account. A guest has none.
    var accountLine: String? {
        isSignedIn ? PaywallModel.signedInLine : nil
    }

    /// The plan cards the body renders for the current offering (empty until one is loaded).
    var planPresentations: [PaywallPlanCopy.Plan] {
        let monthly = plans.first { $0.packageType == .monthly }
        return plans.map { product in
            PaywallPlanCopy.plan(
                product,
                monthly: monthly,
                isSelected: product.identifier == selectedProductID
            )
        }
    }

    /// The plan rows shown when no offering can be read: signed out, offline, or still loading.
    var placeholderPlans: [PaywallPlanCopy.Plan] {
        guard plans.isEmpty else { return [] }
        if isOffline { return PaywallPlanCopy.offlinePlaceholders }
        if !isSignedIn { return PaywallPlanCopy.priceUnavailablePlaceholders }
        return []
    }

    /// Banner copy for the states that must be truthful about what happened.
    var statusMessage: String? {
        switch phase {
        case .unavailable(let message): return message
        case .purchaseCancelled: return "Purchase cancelled. No access was granted."
        case .purchaseFailed: return "Purchase could not be completed. Try again."
        case .entitled: return "Premium access confirmed."
        default: return nil
        }
    }

    /// The board's error card (11-08/11-09): a titled message with the action that fixes it.
    var notice: SupportNotice? {
        switch phase {
        case .unavailable(let message):
            return SupportNotice(title: "Couldn't load plans", message: message, action: .retryLoad)
        case .purchaseFailed:
            if lastOperation == .restore {
                return SupportNotice(
                    title: "Couldn't restore purchases",
                    message: restoreFailureMessage,
                    action: .retryRestore
                )
            }
            return SupportNotice(
                title: "The purchase didn't go through",
                message: purchaseFailureMessage,
                action: .retryPurchase
            )
        case .loadingPlans, .ready, .processing, .purchaseCancelled, .entitled:
            return nil
        }
    }

    /// The error card of the sign-in sheet: the provider failure of the last optional sign-in attempt.
    /// It belongs to the sheet, not to the offer, because the purchase never waits on it.
    var authNotice: SupportNotice? {
        guard let authError else { return nil }
        return SupportNotice(
            title: authFailureTitle,
            message: authError,
            action: authProvider == .google ? .retryGoogle : nil
        )
    }

    /// True when the card in the offer area *is* the settled outcome — a purchase that failed — so
    /// the surface states it through the outcome banner QA reads (`paywall.status`) rather than
    /// through the offer-area notice id. A failed restore and an unavailable offering stay notices:
    /// their copy is about the offering, not about a purchase that did not complete.
    var noticeIsSettledOutcome: Bool {
        phase == .purchaseFailed && lastOperation == .purchase
    }

    private var purchaseFailureMessage: String {
        switch failure {
        case .network:
            return "Check your connection and try again."
        case .receiptOwnedByOtherAccount:
            return "This purchase belongs to another account. Restore purchases to use it here."
        case .storeProblem:
            return "The App Store didn't finish it. Try again in a moment."
        case .cancelled, .other, .none:
            return "The App Store didn't finish it. If you were charged, tap Restore purchases."
        }
    }

    private var restoreFailureMessage: String {
        switch failure {
        case .network:
            return "Check your connection and try again."
        default:
            return "The App Store didn't respond. Check your connection and try again."
        }
    }

    private var authFailureTitle: String {
        switch authProvider {
        case .apple: return "Couldn't sign in with Apple"
        case .google: return "Couldn't sign in with Google"
        case .email, .none: return "Couldn't sign in"
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        connectivity.start()
        isOffline = connectivity.isOffline
        // The paywall ignores session events before `start()`, so adoption happens here rather than in
        // `init`; the scope owns the subscription from now on.
        scope.adopt(self)
        Task { [weak self] in
            guard let self else { return }
            // Signed in or not, the paywall is the same purchase surface: a guest buys on the
            // anonymous customer, so the offering is read and the phase decided the same way.
            self.isSignedIn = await self.boundary.hasStoredSession()
            await self.loadPlans()
            self.emitView()
        }
    }

    /// The optional sign-in sheet is opening: an error from an earlier attempt is not this attempt's.
    func prepareSignIn() {
        guard !isAuthenticating else { return }
        authError = nil
        authProvider = nil
    }

    /// Optional sign-in from the paywall (Google): on success the paywall continues exactly as it does
    /// for an Account, through `adoptSignedInSession`.
    func signIn() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        authError = nil
        authProvider = .google
        defer { isAuthenticating = false }

        switch await signInAction.run() {
        case .succeeded:
            await adoptSignedInSession()
        case .cancelled:
            break
        case .failed(let text):
            authError = text
        }
    }

    /// Sign in with Apple from the paywall (App Review 4.8): a third-party sign-in is offered, so
    /// Apple's must be offered beside it and land in the same outcome. Success resumes exactly like
    /// the Google path (`adoptSignedInSession` → `loadPlans`); a dismissed Apple sheet is a no-op
    /// with no banner, because the user chose to cancel rather than failed to sign in.
    func signInWithApple() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        authError = nil
        authProvider = .apple
        defer { isAuthenticating = false }

        switch await appleSignInAction.run() {
        case .succeeded:
            await adoptSignedInSession()
        case .cancelled:
            break
        case .failed(let text):
            authError = text
        }
    }

    /// Email sign-in seam (PLAN §4): the sheet signs in through `SessionBoundary`; when it reports
    /// success, the paywall re-checks the same boundary and lands in the same isSignedIn/loadPlans()
    /// outcome as the Google path. Call-site only — the phase machine is untouched.
    func resumeAfterEmailSignIn() async {
        await adoptSignedInSession()
    }

    private func adoptSignedInSession() async {
        isSignedIn = await boundary.hasStoredSession()
        guard isSignedIn else { return }
        await loadPlans()
    }

    func loadPlans() async {
        let epoch = sessionEpoch
        phase = .loadingPlans
        offeringReadsInFlight += 1
        deferredPush = nil
        defer { offeringReadsInFlight -= 1 }
        let read = await offerings.offering(using: gateway)
        guard epoch == sessionEpoch else { return }
        isSignedIn = await boundary.hasStoredSession()
        guard epoch == sessionEpoch else { return }
        // An offering fetch that resolved to a transient provider state crossed an identity
        // transition: it holds no plans, so it must not overwrite the phase the gateway's own pushes
        // establish (and it must never own the busy phase).
        guard read.state != .loading, read.state != .purchasePending else {
            // A settled push that arrived during this read was held back; with nothing settled by the
            // read itself, it is the answer.
            if let held = deferredPush {
                deferredPush = nil
                apply(held)
            }
            return
        }
        deferredPush = nil
        apply(entitlementCheckedAgainstGateway(read))
    }

    /// The shared offering is cached across sessions, so the access it carries can be another
    /// customer's: only the gateway's own, current snapshot may say "entitled". A guest who signed out
    /// of a subscriber's account must not be shown that account's Premium.
    /// The same cache can also be older than a purchase made since: when the gateway is entitled now, that
    /// is the answer, with the cached plans.
    private func entitlementCheckedAgainstGateway(_ read: PurchaseSnapshot) -> PurchaseSnapshot {
        let current = gateway.snapshot.state
        if current == .entitled, read.state == .notEntitled {
            return PurchaseSnapshot(state: .entitled, products: read.products)
        }
        guard read.state == .entitled, current != .entitled else { return read }
        return PurchaseSnapshot(state: .notEntitled, products: read.products)
    }

    func retry() async {
        await loadPlans()
    }

    func purchase() async {
        guard let selectedPlan, phase != .processing else { return }
        let epoch = sessionEpoch
        let operation = beginOperation()
        lastOperation = .purchase
        failure = nil
        phase = .processing
        invite.purchaseWillStart(isGuest: !isSignedIn, accountsAvailable: accountsAvailable())
        let snapshot = await gateway.purchase(packageID: selectedPlan.identifier)
        endOperation(operation)
        // A result that crossed a session change belongs to nobody on this screen: no invitation for it.
        guard epoch == sessionEpoch else {
            invite.purchaseDidFinish(entitled: false)
            return
        }
        apply(snapshot, fromOperation: operation)
        if snapshot.state == .entitled { syncTracker.markPending() }
        invite.purchaseDidFinish(entitled: snapshot.state == .entitled)
    }

    func restore() async {
        guard phase != .processing else { return }
        emit(PaywallEvent.restoreTap, accountParameters)
        let epoch = sessionEpoch
        let operation = beginOperation()
        lastOperation = .restore
        failure = nil
        phase = .processing
        let snapshot = await gateway.restore()
        endOperation(operation)
        guard epoch == sessionEpoch else { return }
        apply(snapshot, fromOperation: operation)
        if snapshot.state == .entitled { syncTracker.markPending() }
    }

    func select(_ productID: String) {
        selectedProductID = productID
        guard plans.contains(where: { $0.identifier == productID }) else { return }
        emit(PaywallEvent.planSelect, accountParameters.merging(["plan": planKey]) { _, new in new })
    }

    // MARK: - Primary action and the funnel seam

    /// What the one primary button does in the current state. The decision lives here, not in a
    /// `View` body, because the build-18 HIGH blocker was a signed-out CTA that did nothing and no
    /// test could reach a decision made inside `body`. Signed in or not, an enabled CTA buys.
    enum PaywallPrimaryAction: Equatable {
        case purchase
        case blocked
    }

    func tapPrimary() -> PaywallPrimaryAction {
        guard isCTAEnabled else { return .blocked }
        var parameters = accountParameters
        parameters["action"] = "purchase"
        parameters["plan"] = planKey
        emit(PaywallEvent.ctaTap, parameters)
        return .purchase
    }

    /// The cover is gone (the X, or the platform dismissing it). Called by the presentation, guarded
    /// so one dismissal is one event.
    func noteDismissed() {
        guard !hasNotedDismissal else { return }
        hasNotedDismissal = true
        var parameters = accountParameters
        parameters["entitled"] = phase == .entitled ? "true" : "false"
        emit(PaywallEvent.close, parameters)
    }

    /// The parameters every paywall event carries. Enumerated strings only: no account id, no email,
    /// no app user id, no token and no price.
    private var accountParameters: [String: String] {
        ["trigger": trigger.rawValue, "signed_in": isSignedIn ? "true" : "false"]
    }

    private var planKey: String {
        guard let plan = selectedPlan else { return "none" }
        return PaywallPlanCatalog.isAnnual(plan) ? "annual" : "monthly"
    }

    /// `plans_state` reports what the sheet actually shows at the moment the view event fires.
    private var plansState: String {
        if isOffline { return "offline" }
        switch phase {
        case .loadingPlans: return "loading"
        case .unavailable: return "unavailable"
        case .ready, .processing, .purchaseCancelled, .purchaseFailed, .entitled: return "ready"
        }
    }

    private func emitView() {
        guard !hasEmittedView else { return }
        hasEmittedView = true
        var parameters = accountParameters
        parameters["plans_state"] = plansState
        emit(PaywallEvent.view, parameters)
    }

    private func emit(_ name: String, _ parameters: [String: String]) {
        analytics(name, parameters)
    }

    // MARK: - ownership of account-dependent state

    private func observeGateway() {
        snapshotCancellable = gateway.snapshots.sink { [weak self] snapshot in
            guard let self else { return }
            Task { await self.reconcile(with: snapshot) }
        }
    }

    /// Connectivity is a real input to the state machine: the offline boards (11-11, 11-20) are drawn
    /// from the network path, and coming back online retries the offering that could not load.
    private func observeConnectivity() {
        connectivityCancellable = connectivity.changes
            // The subscription closure belongs to the main actor; delivering the path change on the
            // main queue is what makes that isolation true at the call site.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] offline in
                guard let self else { return }
                Task { await self.applyConnectivity(isOffline: offline) }
            }
    }

    private func applyConnectivity(isOffline offline: Bool) async {
        let reconnected = isOffline && !offline
        guard offline != isOffline else { return }
        isOffline = offline
        guard reconnected, !isBusy else { return }
        if case .unavailable = phase {
            await loadPlans()
        }
    }

    /// Sign-out and unauthorized clears invalidate the paywall's account-dependent state, including
    /// while a sheet is already open. Same rule the hand-written event loop applied.
    func resetForSessionChange(_ event: SessionEvent) {
        switch event {
        case .signedOut, .signInRequired:
            // A model that is already signed out holds nothing account-bound to drop, and clearing
            // it here would race the price preview (the session probe fires this event right after
            // `start()`). A live session is still invalidated, sheet open or not.
            //
            // `isSignedIn` can already read false here (a gateway push re-reads the boundary before this
            // event is delivered), and an `.entitled` phase at that point is still the Account's.
            guard isSignedIn || phase == .entitled else { return }
            invalidateAccountState()
        case .signedIn:
            break
        }
    }

    /// The gateway can grant or drop entitlement outside a tap here (a delegate push, a purchase
    /// from another surface, a sign-out that clears the provider). Mirror it, and never keep access
    /// the current identity cannot justify.
    private func reconcile(with snapshot: PurchaseSnapshot) async {
        let epoch = sessionEpoch
        let signedIn = await boundary.hasStoredSession()
        guard epoch == sessionEpoch else { return }
        isSignedIn = signedIn
        switch snapshot.state {
        case .entitled:
            adoptPlans(from: snapshot)
            phase = .entitled
        case .loading, .purchasePending:
            // A transient provider state is not an outcome: a settled snapshot always decides the
            // phase, so a transition in the gateway can never park the sheet in a busy state.
            break
        default:
            // While this presentation is still reading its own offering, that read decides the phase:
            // a push that carries no plans yet would paint "unavailable" for a price on its way.
            guard offeringReadsInFlight == 0 else {
                deferredPush = snapshot
                return
            }
            apply(snapshot)
        }
    }

    /// A sign-out ends the Account's customer. The guest that follows is a different customer: nothing
    /// the Account held carries over, so the paywall drops it and reads the guest's own answer.
    /// Prices are a store fact, not account state, and stay on the cards meanwhile.
    private func invalidateAccountState() {
        sessionEpoch &+= 1
        activeOperation = nil
        isSignedIn = false
        authError = nil
        authProvider = nil
        failure = nil
        lastOperation = nil
        isAuthenticating = false
        phase = .loadingPlans
        Task { await loadPlans() }
    }

    // MARK: - state mapping

    private func beginOperation() -> UInt64 {
        operationCounter &+= 1
        activeOperation = operationCounter
        return operationCounter
    }

    /// Only the operation that still owns the phase may release it.
    private func endOperation(_ token: UInt64) {
        guard activeOperation == token else { return }
        activeOperation = nil
    }

    private func apply(_ snapshot: PurchaseSnapshot, fromOperation: UInt64? = nil) {
        // Only the operation that currently owns the phase may keep the sheet busy: another
        // operation's result (a superseded purchase, say) leaves the live one alone. Once nothing
        // is running, any settled snapshot takes over, so a stale busy phase cannot wedge the sheet.
        if let activeOperation, fromOperation != activeOperation { return }
        // The failure kind belongs to the settled snapshot that carries it; a snapshot without one
        // clears it, so an old error can never caption a later state.
        failure = snapshot.failure
        switch snapshot.state {
        case .unconfigured:
            plans = []
            phase = .unavailable("Premium is temporarily unavailable. Please try again later.")
        case .noOffering:
            plans = []
            phase = .unavailable("Plans are temporarily unavailable. Retry to check again.")
        case .loading, .purchasePending:
            phase = fromOperation != nil ? .processing : .loadingPlans
        case .purchaseCancelled:
            adoptPlans(from: snapshot)
            phase = .purchaseCancelled
        case .purchaseFailed:
            adoptPlans(from: snapshot)
            phase = .purchaseFailed
        case .entitled:
            adoptPlans(from: snapshot)
            phase = .entitled
        case .notEntitled, .billingRetry, .expired, .revoked:
            adoptPlans(from: snapshot)
            // An entitlement lapse (expired/revoked/billing retry) can still buy again, so the
            // plans stay actionable; an empty offering is an unavailable state, not an empty list.
            phase = plans.isEmpty
                ? .unavailable("Plans are temporarily unavailable. Retry to check again.")
                : .ready
        }
    }

    private func adoptPlans(from snapshot: PurchaseSnapshot) {
        plans = PaywallPlanCatalog.ordered(snapshot.products)
        if let selectedProductID, plans.contains(where: { $0.identifier == selectedProductID }) {
            return
        }
        selectedProductID = plans.first(where: PaywallPlanCatalog.isAnnual)?.identifier
            ?? plans.first?.identifier
    }
}
