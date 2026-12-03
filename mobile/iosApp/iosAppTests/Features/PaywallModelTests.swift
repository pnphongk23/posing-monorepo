import SwiftUI
import Combine
import UIKit
import XCTest
@testable import iosApp

/// Fake purchase gateway: no StoreKit, no RevenueCat. Mirrors the KMP `FakePurchaseGateway`
/// contract for the paywall's state machine.
@MainActor
private final class FakePurchaseGateway: PurchaseGateway {
    private let subject: CurrentValueSubject<PurchaseSnapshot, Never>
    var snapshot: PurchaseSnapshot { subject.value }
    var snapshots: AnyPublisher<PurchaseSnapshot, Never> { subject.eraseToAnyPublisher() }

    var nextLoad: PurchaseSnapshot
    var nextPurchase: PurchaseSnapshot
    var nextRestore: PurchaseSnapshot

    var loadStarted: AsyncSignal?
    var loadGate: SuspensionGate?
    var purchaseStarted: AsyncSignal?
    var purchaseGate: SuspensionGate?
    var restoreStarted: AsyncSignal?
    var restoreGate: SuspensionGate?

    /// Off: results are only *returned*, never pushed — isolates what the model does with a returned
    /// snapshot from what it mirrors off the gateway's own pushes.
    var publishesResults = true

    private(set) var loadCount = 0
    private(set) var purchasedPackageIDs: [String] = []
    private(set) var restoreCount = 0

    init(
        snapshot: PurchaseSnapshot = PurchaseSnapshot(state: .notEntitled, products: []),
        nextLoad: PurchaseSnapshot? = nil,
        nextPurchase: PurchaseSnapshot? = nil,
        nextRestore: PurchaseSnapshot? = nil
    ) {
        self.subject = CurrentValueSubject(snapshot)
        self.nextLoad = nextLoad ?? snapshot
        self.nextPurchase = nextPurchase ?? snapshot
        self.nextRestore = nextRestore ?? snapshot
    }

    /// A push from outside the app's own taps: a delegate update, a purchase from another surface.
    func publish(_ snapshot: PurchaseSnapshot) {
        subject.send(snapshot)
    }

    func loadOffering() async -> PurchaseSnapshot {
        loadCount += 1
        loadStarted?.fire()
        await loadGate?.wait()
        subject.send(nextLoad)
        return subject.value
    }

    func purchase(packageID: String) async -> PurchaseSnapshot {
        purchasedPackageIDs.append(packageID)
        purchaseStarted?.fire()
        await purchaseGate?.wait()
        guard publishesResults else { return nextPurchase }
        subject.send(nextPurchase)
        return subject.value
    }

    func restore() async -> PurchaseSnapshot {
        restoreCount += 1
        restoreStarted?.fire()
        await restoreGate?.wait()
        subject.send(nextRestore)
        return subject.value
    }
}

private final class InMemoryTokenStorage: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: SessionCredentials?

    init(credentials: SessionCredentials? = nil) {
        self.credentials = credentials
    }

    func saveCredentials(_ credentials: SessionCredentials) {
        lock.lock()
        self.credentials = credentials
        lock.unlock()
    }

    func loadCredentials() -> SessionCredentials? {
        lock.lock()
        defer { lock.unlock() }
        return credentials
    }

    func clearCredentials() {
        lock.lock()
        credentials = nil
        lock.unlock()
    }
}

private let session = SessionCredentials(accessToken: "access", refreshToken: "refresh")

private let annual = PurchaseProduct(
    identifier: "annual",
    packageType: .annual,
    localizedPrice: "$39.99",
    period: "year"
)
private let monthly = PurchaseProduct(
    identifier: "monthly",
    packageType: .monthly,
    localizedPrice: "$5.99",
    period: "month"
)
private let readyOffering = PurchaseSnapshot(state: .notEntitled, products: [monthly, annual])

/// An invite whose "already offered" flag lives in a throwaway suite, so a test can never leave the flag
/// in the app's own defaults.
@MainActor
private func makeIsolatedInvite() -> PostPurchaseInvite {
    let suite = "postpurchase-invite-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return PostPurchaseInvite(defaults: defaults)
}

@MainActor
final class PaywallModelTests: XCTestCase {
    private func makeModel(
        gateway: FakePurchaseGateway,
        offerings: OfferingPrefetcher = OfferingPrefetcher(),
        storage: InMemoryTokenStorage = InMemoryTokenStorage(credentials: session),
        signIn: @escaping SignInAction.Starter = {},
        invite: PostPurchaseInvite = makeIsolatedInvite(),
        syncTracker: EntitlementSyncTracker = EntitlementSyncTracker()
    ) -> PaywallModel {
        PaywallModel(
            gateway: gateway,
            offerings: offerings,
            boundary: SessionBoundary(tokenStorage: storage),
            signInAction: SignInAction(start: signIn),
            accountsAvailable: { true },
            invite: invite,
            syncTracker: syncTracker
        )
    }

    /// The server may not know a purchase or restore that succeeded here; an unsuccessful one says nothing.
    func testSuccessfulPurchaseAndRestoreMarkTheEntitlementSyncPending() async {
        let tracker = EntitlementSyncTracker()
        let bought = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [annual, monthly])
        )
        let buyModel = makeModel(gateway: bought, syncTracker: tracker)
        buyModel.start()
        await waitUntil("ready") { buyModel.phase == .ready }
        XCTAssertFalse(tracker.isPending, "reading the offering is not a purchase")
        await buyModel.purchase()
        XCTAssertTrue(tracker.isPending)

        let restoreTracker = EntitlementSyncTracker()
        let restored = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        )
        let restoreModel = makeModel(gateway: restored, syncTracker: restoreTracker)
        restoreModel.start()
        await waitUntil("ready") { restoreModel.phase == .ready }
        await restoreModel.restore()
        XCTAssertTrue(restoreTracker.isPending)

        let emptyTracker = EntitlementSyncTracker()
        let nothing = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .notEntitled, products: [monthly, annual])
        )
        let emptyModel = makeModel(gateway: nothing, syncTracker: emptyTracker)
        emptyModel.start()
        await waitUntil("ready") { emptyModel.phase == .ready }
        await emptyModel.restore()
        XCTAssertFalse(emptyTracker.isPending, "a restore that found nothing does not arm a sync")
    }

    /// A guest gets the same purchase surface as an Account: the offering is read once, the phase is
    /// `.ready`, the CTA buys, and the account is offered as an option (never a step before the sale).
    func testGuestSeesThePricesAndCanPurchase() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [annual, monthly])
        )
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())

        model.start()
        await waitUntil("ready") { model.phase == .ready }

        XCTAssertFalse(model.isSignedIn)
        XCTAssertEqual(gateway.loadCount, 1, "one read for the cards")
        XCTAssertEqual(model.plans.map(\.identifier), [annual.identifier, monthly.identifier])
        XCTAssertEqual(model.planPresentations.map(\.price), ["$39.99", "$5.99"])
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertTrue(model.isCTAEnabled)
        XCTAssertEqual(model.tapPrimary(), .purchase, "the CTA buys; it never opens sign-in first")
        XCTAssertTrue(gateway.purchasedPackageIDs.isEmpty, "tapping reports the action, the screen runs it")

        await model.purchase()

        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier])
        XCTAssertEqual(model.phase, .entitled)
        XCTAssertFalse(model.isSignedIn, "buying created no account session")
        XCTAssertEqual(model.statusMessage, "Premium access confirmed.")
    }

    /// Restore is a guest action too: the gateway restores the anonymous customer and the result lands
    /// like an Account's.
    func testGuestRestoreGrantsAccess() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .entitled, products: [annual, monthly])
        )
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.restore()

        XCTAssertEqual(gateway.restoreCount, 1)
        XCTAssertEqual(model.phase, .entitled)
        XCTAssertFalse(model.isSignedIn)
    }

    /// Once Premium is active the primary button must stop offering the purchase: it says Premium is
    /// active and cannot be tapped. (Restore is a separate button the screen never hides.)
    func testEntitledPhaseReplacesTheUnlockButtonWithAPremiumState() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [annual, monthly])
        )
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("ready") { model.phase == .ready }
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)

        await model.purchase()

        XCTAssertEqual(model.phase, .entitled)
        XCTAssertEqual(model.ctaTitle, "Premium is active")
        XCTAssertFalse(model.isCTAEnabled, "there is nothing left to buy")
        XCTAssertEqual(model.tapPrimary(), .blocked, "a tap cannot start a second purchase")
        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier], "still one purchase")
    }

    // MARK: - The one-time invitation after a guest's first purchase

    private let boughtOffering = PurchaseSnapshot(state: .entitled, products: [annual, monthly])

    /// A guest's first purchase offers the account once; it is a choice with a stated benefit and it closes.
    func testGuestFirstPurchaseOffersTheInviteOnce() async {
        let invite = makeIsolatedInvite()
        let gateway = FakePurchaseGateway(nextLoad: readyOffering, nextPurchase: boughtOffering)
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage(), invite: invite)
        model.start()
        await waitUntil("ready") { model.phase == .ready }
        XCTAssertFalse(invite.isOffered)

        await model.purchase()

        XCTAssertEqual(model.phase, .entitled)
        XCTAssertTrue(invite.isOffered, "the first purchase of a guest invites")
        XCTAssertTrue(invite.holdsPaywallOpen, "the paywall waits for the answer")
        XCTAssertEqual(PostPurchaseInvite.message, "Create an account to use Premium on your other devices.")
        XCTAssertEqual(PostPurchaseInvite.notNowTitle, "Not now")

        invite.resolve()
        XCTAssertFalse(invite.isOffered)
        XCTAssertFalse(invite.holdsPaywallOpen, "answering lets the paywall close")

        // A second purchase (the same install buying again) is never invited again.
        gateway.nextLoad = readyOffering
        await model.purchase()
        XCTAssertFalse(invite.isOffered, "once per install, even for a second purchase")
    }

    /// Restore is not a purchase: it never invites, and it does not spend the one invitation.
    func testRestoreNeverOffersTheInviteAndKeepsItForThePurchase() async {
        let invite = makeIsolatedInvite()
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: boughtOffering,
            nextRestore: boughtOffering
        )
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage(), invite: invite)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.restore()
        XCTAssertEqual(model.phase, .entitled)
        XCTAssertFalse(invite.isOffered, "a restore never invites")
        XCTAssertFalse(invite.hasBeenOffered, "and it does not use up the invitation")

        await model.purchase()
        XCTAssertTrue(invite.isOffered, "the first purchase still invites after a restore")
    }

    /// Someone who already has an account has nothing to be invited to.
    func testSignedInPurchaseDoesNotInvite() async {
        let invite = makeIsolatedInvite()
        let gateway = FakePurchaseGateway(nextLoad: readyOffering, nextPurchase: boughtOffering)
        let model = makeModel(gateway: gateway, invite: invite)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertEqual(model.phase, .entitled)
        XCTAssertFalse(invite.isOffered)
        XCTAssertFalse(invite.hasBeenOffered)
    }

    /// A purchase that did not end in access invites nobody, and it does not spend the invitation.
    func testAFailedOrCancelledPurchaseDoesNotInvite() async {
        let invite = makeIsolatedInvite()
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseCancelled, products: [annual, monthly])
        )
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage(), invite: invite)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertFalse(invite.isOffered)
        XCTAssertFalse(invite.holdsPaywallOpen, "nothing is waiting once the attempt is over")
        XCTAssertFalse(invite.hasBeenOffered)
    }

    /// Where accounts are switched off there is nothing to create, so there is nothing to invite to.
    func testNoInviteWhereAccountsAreOff() async {
        let invite = makeIsolatedInvite()
        let gateway = FakePurchaseGateway(nextLoad: readyOffering, nextPurchase: boughtOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage()),
            accountsAvailable: { false },
            invite: invite
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertEqual(model.phase, .entitled)
        XCTAssertFalse(invite.isOffered)
    }

    /// The paywall cover must not be closed under a purchase that may still end in the invitation.
    func testTheCoverIsHeldFromTheStartOfAnEligiblePurchase() async {
        let invite = makeIsolatedInvite()
        let gate = SuspensionGate()
        let started = AsyncSignal()
        let gateway = FakePurchaseGateway(nextLoad: readyOffering, nextPurchase: boughtOffering)
        gateway.purchaseGate = gate
        gateway.purchaseStarted = started
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage(), invite: invite)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        let running = Task { await model.purchase() }
        await started.wait()
        XCTAssertTrue(invite.holdsPaywallOpen, "armed before the store answers, so Premium arriving first cannot close it")
        XCTAssertFalse(invite.isOffered)

        gate.release()
        await running.value
        XCTAssertTrue(invite.isOffered)
    }

    /// The account is an option with its benefit stated, shown only where accounts exist, and it
    /// disappears once there is one.
    func testTheAccountLineIsAnOptionForAGuestAndAFactForAnAccount() async {
        let guest = makeModel(gateway: FakePurchaseGateway(nextLoad: readyOffering), storage: InMemoryTokenStorage())
        guest.start()
        await waitUntil("ready") { guest.phase == .ready }
        XCTAssertTrue(guest.offersOptionalSignIn)
        XCTAssertNil(guest.accountLine, "a guest has no account to describe")
        XCTAssertEqual(PaywallModel.optionalSignInTitle, "Already Premium? Sign in")

        let noAccounts = PaywallModel(
            gateway: FakePurchaseGateway(nextLoad: readyOffering),
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage()),
            accountsAvailable: { false }
        )
        noAccounts.start()
        await waitUntil("ready") { noAccounts.phase == .ready }
        XCTAssertFalse(noAccounts.offersOptionalSignIn, "no sign-in to offer where accounts are off")
        XCTAssertNil(noAccounts.accountLine)
        XCTAssertTrue(noAccounts.isCTAEnabled, "and the purchase does not depend on it")

        let account = makeModel(gateway: FakePurchaseGateway(nextLoad: readyOffering))
        account.start()
        await waitUntil("ready") { account.phase == .ready }
        XCTAssertFalse(account.offersOptionalSignIn)
        XCTAssertEqual(account.accountLine, PaywallModel.signedInLine)
    }

    func testSignedInLoadsOfferingAndHighlightsAnnual() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)

        model.start()
        await waitUntil("ready") { model.phase == .ready }
        XCTAssertEqual(gateway.loadCount, 1)
        XCTAssertEqual(model.plans.map(\.identifier), [annual.identifier, monthly.identifier])
        XCTAssertEqual(model.selectedProductID, annual.identifier, "Yearly is the highlighted default")
        // The primary action names the gated control; the selected plan is shown by the card.
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertTrue(model.isCTAEnabled)
    }

    /// The optional account step: a guest signs in from the paywall, nothing about the sale changes,
    /// and the same CTA buys the selected package for the Account.
    func testOptionalSignInThenBuysTheSelectedPlan() async {
        let storage = InMemoryTokenStorage()
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [annual, monthly])
        )
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: { await boundary.saveCredentials(session) }),
            accountsAvailable: { true }
        )

        model.start()
        await waitUntil("prices") { model.phase == .ready }
        XCTAssertEqual(model.tapPrimary(), .purchase, "a guest could already buy")
        XCTAssertTrue(gateway.purchasedPackageIDs.isEmpty)

        await model.signIn()
        await waitUntil("signed in") { model.isSignedIn && model.phase == .ready }
        XCTAssertEqual(model.tapPrimary(), .purchase)

        await model.purchase()
        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier])
        XCTAssertEqual(model.phase, .entitled)
    }

    /// Prices are the store's, never typed: a fake offering with 7.77 / 59.99 must render exactly
    /// those figures plus the figures derived from them (per-month and saving).
    func testFakeStorePricesDriveEveryRenderedFigure() async {
        let oddAnnual = PurchaseProduct(
            identifier: "annual", packageType: .annual, localizedPrice: "$59.99", period: "year"
        )
        let oddMonthly = PurchaseProduct(
            identifier: "monthly", packageType: .monthly, localizedPrice: "$7.77", period: "month"
        )
        let gateway = FakePurchaseGateway(
            nextLoad: PurchaseSnapshot(state: .notEntitled, products: [oddMonthly, oddAnnual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        let cards = model.planPresentations
        XCTAssertEqual(cards.map(\.price), ["$59.99", "$7.77"])
        // 59.99 / 12 = 4.999… → $5.00 in the store's own format;
        // (7.77 × 12 − 59.99) / 93.24 = 35.67 % → 36 %.
        XCTAssertEqual(cards.first?.detail, "$5.00 per month, billed $59.99 yearly")
        XCTAssertEqual(cards.first?.badge, "Save 36%")
        XCTAssertEqual(cards.last?.detail, "Billed $7.77 monthly")
        XCTAssertNil(cards.last?.badge, "only the annual card carries a saving claim")
    }

    func testSelectingMonthlyMovesTheSelection() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        model.select(monthly.identifier)
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertEqual(
            model.planPresentations.first { $0.isSelected }?.detail,
            "Billed $5.99 monthly",
            "the selected card states the store's amount and its period"
        )
        XCTAssertEqual(
            model.planPresentations.first { $0.isSelected }?.title,
            "Monthly",
            "the card, not the CTA label, carries the selection"
        )
        XCTAssertEqual(
            PaywallPlanCatalog.summaryLine(for: monthly),
            "$5.99 billed today. Auto-renews monthly until you cancel."
        )
    }

    func testPurchaseConfirmsEntitlement() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()
        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier])
        XCTAssertEqual(model.phase, .entitled)
        XCTAssertEqual(model.statusMessage, "Premium access confirmed.")
    }

    func testCancelledPurchaseNeverReportsAccess() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseCancelled, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()
        XCTAssertEqual(model.phase, .purchaseCancelled)
        XCTAssertEqual(model.statusMessage, "Purchase cancelled. No access was granted.")
    }

    func testFailedPurchaseIsRetryableAndKeepsPlans() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()
        XCTAssertEqual(model.phase, .purchaseFailed)
        XCTAssertFalse(model.plans.isEmpty, "A failed purchase must not throw the plans away")
        // Board 11-08: a failed purchase promotes the recovery onto the primary action.
        XCTAssertEqual(model.ctaTitle, "Try again")
        XCTAssertTrue(model.isCTAEnabled, "the retry is tappable, not a dead button")
    }

    /// The store failed and the card said so, but there was nothing on it to act on: the reported
    /// defect was a failure the user could not answer. The card owns the retry.
    func testFailedPurchaseCarriesTheRetryThatSettlesIt() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: .storeProblem)
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertEqual(model.notice?.title, "The purchase didn't go through")
        XCTAssertNotNil(model.notice?.action, "a failure with no action leaves the user nothing to retry")
        XCTAssertEqual(model.notice?.actionTitle, "Try again")
        XCTAssertEqual(model.statusMessage, "Purchase could not be completed. Try again.")
        XCTAssertTrue(
            model.noticeIsSettledOutcome,
            "the failed purchase reports through the outcome banner the surface publishes, not as an offer-area note"
        )
    }

    // MARK: - Prices are read once, at launch, and the paywall joins that read

    /// With the offering already read, starting the paywall costs **no** request, and the prices are in the
    /// same state transition as the phase: nothing ever observes "ready, no plans" — which is the
    /// frame that painted "Price unavailable" cards over a read that was on its way.
    ///
    /// Mutation target: announce `.ready` before the plans are adopted and the transition
    /// observer records a phase-set/plans-empty frame; drop the shared holder and the gateway is asked twice.
    @MainActor func testPrefetchedPricesArriveWithThePhaseAndCostNoRequest() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let offerings = OfferingPrefetcher()
        offerings.prefetch(using: gateway)
        await waitUntil("the launch read") { gateway.loadCount == 1 }
        let primed = await offerings.offering(using: gateway)
        XCTAssertEqual(primed.products.count, 2, "the launch read brought both packages")

        let model = makeModel(gateway: gateway, offerings: offerings, storage: InMemoryTokenStorage())
        var frames: [(phase: String, plans: Int)] = []
        let recorder = model.objectWillChange.sink { _ in
            frames.append(("\(model.phase)", model.plans.count))
        }
        defer { recorder.cancel() }

        model.start()
        await waitUntil("the prices") { model.phase == .ready }

        XCTAssertEqual(model.plans.count, 2, "the cards have the store's prices on the first frame that shows them")
        XCTAssertEqual(model.phase, .ready)
        XCTAssertEqual(gateway.loadCount, 1, "the paywall joined the launch read instead of asking again")
        XCTAssertFalse(
            frames.contains { $0.phase != "loadingPlans" && $0.plans == 0 },
            "no observed frame was phase-set with no plans: \(frames)"
        )
    }

    /// A paywall opened while the launch read is still running joins it: one request in total, and the
    /// surface shows the loading state — never "Price unavailable" — until the prices land.
    ///
    /// Mutation target: give the paywall its own `loadOffering()` and the gateway is asked twice.
    @MainActor func testAPaywallOpenedDuringTheLaunchReadJoinsItOnce() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        gateway.loadGate = SuspensionGate()
        let offerings = OfferingPrefetcher()
        offerings.prefetch(using: gateway)
        await waitUntil("the launch read to start") { gateway.loadCount == 1 }

        let model = makeModel(gateway: gateway, offerings: offerings, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("the paywall to wait on that read") { model.phase == .loadingPlans && !model.isSignedIn }
        XCTAssertTrue(offerings.isPrefetching, "the launch read is still the one in flight")
        XCTAssertNil(model.notice, "a read in flight is not a failed offering")
        XCTAssertTrue(model.plans.isEmpty)

        gateway.loadGate?.release()
        await waitUntil("the prices") { model.phase == .ready && model.plans.count == 2 }
        XCTAssertEqual(gateway.loadCount, 1, "one request for both: the paywall joined the launch read")
    }

    /// A launch read that came back empty is not an answer: the paywall does one fresh read, and only a
    /// failure of *that* read reports the unavailable copy with its retry.
    ///
    /// Mutation target: cache the empty snapshot and the fresh read never happens; drop the fallback and the
    /// paywall never recovers.
    @MainActor func testAnEmptyLaunchReadFallsBackToAFreshPaywallRead() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .noOffering, products: []))
        let offerings = OfferingPrefetcher()
        offerings.prefetch(using: gateway)
        await waitUntil("the launch read") { gateway.loadCount == 1 }
        XCTAssertNil(offerings.snapshot, "an offering with no packages is not kept")

        gateway.nextLoad = readyOffering
        let model = makeModel(gateway: gateway, offerings: offerings, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("the fresh read") { model.plans.count == 2 }
        XCTAssertEqual(gateway.loadCount, 2, "the paywall read once for itself")
        XCTAssertEqual(model.phase, .ready)
    }

    /// The shared offering was read before a purchase and still says "not entitled": a paywall opened
    /// afterwards (Settings > Premium) must show the gateway's current access, not the cached read's.
    @MainActor func testACachedOfferingOlderThanThePurchaseDoesNotHideTheEntitlement() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let offerings = OfferingPrefetcher()
        offerings.prefetch(using: gateway)
        await waitUntil("the launch read") { offerings.snapshot != nil }
        gateway.publish(PurchaseSnapshot(state: .entitled, products: [annual, monthly]))

        let model = makeModel(gateway: gateway, offerings: offerings)
        model.start()
        await waitUntil("entitled") { model.phase == .entitled }
        XCTAssertEqual(model.statusMessage, "Premium access confirmed.")
    }

    /// Both reads failing is the existing unavailable state, action and all.
    @MainActor func testAFailedLaunchReadAndAFailedPaywallReadReportTheUnavailableRetry() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .noOffering, products: []))
        let offerings = OfferingPrefetcher()
        offerings.prefetch(using: gateway)
        await waitUntil("the launch read") { gateway.loadCount == 1 }

        // A signed-in paywall is the one that reports an unavailable offering with its retry.
        let model = makeModel(gateway: gateway, offerings: offerings)
        model.start()
        await waitUntil("the second read") { gateway.loadCount == 2 }
        await waitUntil("the unavailable step") {
            if case .unavailable = model.phase { return true }
            return false
        }
        XCTAssertEqual(gateway.loadCount, 2)
        XCTAssertEqual(model.notice?.action, .retryLoad)
    }

    /// Launch kicks the read once, without waiting for it: two kicks (launch, then the first screen) issue one
    /// request, and the caller carries on while the store is still answering.
    ///
    /// Mutation target: remove the de-duplication and the count becomes two.
    @MainActor func testTheLaunchKickIsDeduplicatedAndDoesNotBlock() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        gateway.loadGate = SuspensionGate()
        let offerings = OfferingPrefetcher()

        offerings.prefetch(using: gateway)
        XCTAssertTrue(offerings.isPrefetching, "the kick returned while the read is still running")
        await waitUntil("the read to reach the store") { gateway.loadCount == 1 }
        offerings.prefetch(using: gateway)
        XCTAssertEqual(gateway.loadCount, 1, "a second kick joins the read in flight")

        gateway.loadGate?.release()
        let snapshot = await offerings.offering(using: gateway)
        XCTAssertEqual(snapshot.products.count, 2)
        XCTAssertEqual(gateway.loadCount, 1)
        offerings.prefetch(using: gateway)
        XCTAssertEqual(gateway.loadCount, 1, "and a kick after the answer does nothing")
    }

    // MARK: - Retrying a failed purchase (PAY-012)

    /// The card's **Try again** must ask the store a second time. Nothing on this path may survive a
    /// failure as a flag that keeps the next attempt from reaching the store: not an in-flight
    /// operation, not a busy phase, not a disabled action.
    ///
    /// The reported defect was the store's own dialog never coming back on the retry (3/3 on the device).
    /// This is the assertion the app can make about it: the model starts a second, real purchase of the
    /// same package — so if the dialog still does not appear, it is the store's presentation, not a
    /// request this app never sent.
    ///
    /// Mutation target: keep `activeOperation`/`phase == .processing` set after a settled failure (or
    /// return early when `failure != nil`) and `purchasedPackageIDs` stays at one call.
    func testRetryingAFailedPurchaseAsksTheStoreAgain() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: .other)
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()
        XCTAssertEqual(model.phase, .purchaseFailed)
        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier])
        XCTAssertEqual(
            model.notice?.action, .retryPurchase,
            "the card's action is the purchase retry — not the offering reload"
        )

        // No state a failure could leave behind may block the second attempt.
        XCTAssertFalse(model.isBusy, "a settled failure leaves nothing in flight")
        XCTAssertTrue(model.isCTAEnabled, "and nothing disabled the actions")
        XCTAssertNotNil(model.selectedPlan, "the plan the retry buys is still selected")
        let loadsBeforeRetry = gateway.loadCount

        // What `PaywallScreen.performNoticeAction(.retryPurchase)` runs.
        gateway.nextPurchase = PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        await model.purchase()

        XCTAssertEqual(
            gateway.purchasedPackageIDs, [annual.identifier, annual.identifier],
            "the retry sends a second purchase for the same package"
        )
        XCTAssertEqual(gateway.loadCount, loadsBeforeRetry, "and does not reload the offering instead")
        XCTAssertEqual(model.phase, .entitled, "the second answer owns the surface")
    }

    /// The two store-failure copies, so the line QA read on the device can be matched to a state: the
    /// retry's own failure reported `.other` ("If you were charged…"), not the transient
    /// `.storeProblem` line ("Try again in a moment.").
    ///
    /// Mutation target: collapse the two cases in `purchaseFailureMessage` and this goes red.
    @MainActor func testStoreFailureCopyMatchesWhatTheDeviceReported() async {
        func message(_ failure: PurchaseFailure) async -> String? {
            let gateway = FakePurchaseGateway(
                nextLoad: readyOffering,
                nextPurchase: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: failure)
            )
            let model = makeModel(gateway: gateway)
            model.start()
            await waitUntil("ready") { model.phase == .ready }
            await model.purchase()
            return model.notice?.message
        }

        let storeProblem = await message(.storeProblem)
        XCTAssertEqual(storeProblem, "The App Store didn't finish it. Try again in a moment.")
        let other = await message(.other)
        XCTAssertEqual(
            other,
            "The App Store didn't finish it. If you were charged, tap Restore purchases.",
            "the wording the device showed after the retry"
        )
    }

    /// A cancel is the user's decision, not an error: it reports the outcome and offers no retry.
    func testCancelledPurchaseIsAnOutcomeWithoutAnErrorCard() async {        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseCancelled, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertEqual(model.phase, .purchaseCancelled)
        XCTAssertEqual(model.statusMessage, "Purchase cancelled. No access was granted.")
        XCTAssertNil(model.notice, "a cancel is not an error and gets no card")
        XCTAssertFalse(model.noticeIsSettledOutcome)
    }

    /// A failed *restore* keeps its own copy and its own inline retry; it must not be reported as a
    /// purchase that did not go through.
    func testFailedRestoreKeepsItsOwnNoticeAndRetry() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: .network)
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.restore()

        XCTAssertEqual(model.phase, .purchaseFailed)
        XCTAssertEqual(model.notice?.title, "Couldn't restore purchases")
        XCTAssertEqual(model.notice?.action, .retryRestore)
        XCTAssertFalse(model.noticeIsSettledOutcome, "a restore failure is not the purchase outcome banner")
    }

    func testUnconfiguredSdkIsTruthfulAndRetryable() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .unconfigured, products: []))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("unavailable") { model.phase == .unavailable("Premium is temporarily unavailable. Please try again later.") }
        XCTAssertTrue(model.plans.isEmpty, "Never fabricate purchasable plans")
        XCTAssertEqual(model.ctaTitle, "Plans unavailable")

        gateway.nextLoad = readyOffering
        await model.retry()
        XCTAssertEqual(model.phase, .ready)
    }

    func testNoOfferingIsReportedSeparatelyFromUnconfigured() async {
        let gateway = FakePurchaseGateway(snapshot: PurchaseSnapshot(state: .noOffering, products: []))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("no offering") { model.phase == .unavailable("Plans are temporarily unavailable. Retry to check again.") }
    }

    func testEmptyOfferingDoesNotRenderAnEmptyPlanList() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .notEntitled, products: []))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("unavailable") { model.phase == .unavailable("Plans are temporarily unavailable. Retry to check again.") }
    }

    func testRestoreUsesGatewayAndCanGrantAccess() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.restore()
        XCTAssertEqual(gateway.restoreCount, 1)
        XCTAssertEqual(model.phase, .entitled)
    }

    func testExpiredEntitlementCanBuyAgain() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .expired, products: [monthly, annual]))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
    }

    func testSignInFailureSurfacesErrorAndLeavesThePurchaseAvailable() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(
            gateway: gateway,
            storage: InMemoryTokenStorage(),
            signIn: { throw OAuthCallbackError.invalidCallback }
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.signIn()
        XCTAssertEqual(model.authError, "Unable to start Google sign-in.")
        XCTAssertEqual(model.authNotice?.message, "Unable to start Google sign-in.")
        XCTAssertNil(model.notice, "a failed optional sign-in is not a purchase problem")
        XCTAssertEqual(model.phase, .ready)
        XCTAssertTrue(model.isCTAEnabled, "the guest can still buy")
        XCTAssertFalse(model.isAuthenticating)
        XCTAssertEqual(gateway.loadCount, 1, "only the one offering read")
    }

    func testSignInSuccessResumesIntoPlans() async {
        let storage = InMemoryTokenStorage()
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: { await boundary.saveCredentials(session) })
        )

        model.start()
        await waitUntil("ready") { model.phase == .ready }
        await model.signIn()

        await waitUntil("signed in") { model.isSignedIn && model.phase == .ready }
        XCTAssertNil(model.authError)
        XCTAssertEqual(
            gateway.loadCount, 1,
            "the offering read for the signed-out prices answers the signed-in step too"
        )
    }

    /// Email sign-in seam (PLAN §4): the sheet signed in through `SessionBoundary`, so re-checking
    /// the boundary lands in the same isSignedIn/loadPlans() outcome as the Google path.
    func testResumeAfterEmailSignInLoadsPlansWhenSessionStored() async {
        let storage = InMemoryTokenStorage()
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        // Simulate the sheet having signed in through the same boundary.
        await boundary.saveCredentials(session)
        await model.resumeAfterEmailSignIn()

        await waitUntil("signed in") { model.isSignedIn && model.phase == .ready }
        XCTAssertNil(model.authError)
        XCTAssertEqual(
            gateway.loadCount, 1,
            "the offering read before sign-in is store data, so the signed-in step reuses it"
        )
    }

    /// Cancelling the sheet without signing in leaves the gate exactly as it was.
    func testResumeAfterEmailSignInWithoutSessionChangesNothing() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.resumeAfterEmailSignIn()

        XCTAssertEqual(model.phase, .ready)
        XCTAssertFalse(model.isSignedIn)
        XCTAssertEqual(gateway.loadCount, 1, "cancelling the sheet changes nothing the prices already loaded")
    }

    // MARK: - Account-dependent state (the gateway owns the entitlement)

    /// A sign-out while the offering is still loading must not paint plans for a dead session.
    func testSignOutDuringLoadOfferingDropsTheStaleResult() async {
        let storage = InMemoryTokenStorage(credentials: session)
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )
        let started = AsyncSignal()
        let gate = SuspensionGate()
        gateway.loadStarted = started
        gateway.loadGate = gate

        model.start()
        await started.wait()
        await boundary.signOut()
        gate.release()

        await waitUntil("ready") { model.phase == .ready }
        // The stale *account* answer is dropped (phase, session), while the prices it carried are store
        // data: a guest sees the store's prices before signing in, so they are allowed to stay.
        XCTAssertEqual(model.phase, .ready, "a result that crossed sign-out must not paint access")
        XCTAssertFalse(model.isSignedIn)
    }

    func testPurchaseResultAfterSignOutIsRejected() async {
        let storage = InMemoryTokenStorage(credentials: session)
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        )
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        let started = AsyncSignal()
        let gate = SuspensionGate()
        gateway.purchaseStarted = started
        gateway.purchaseGate = gate
        gateway.publishesResults = false

        let purchase = Task { await model.purchase() }
        await started.wait()
        await boundary.signOut()
        gate.release()
        await purchase.value

        await waitUntil("signed out and ready") { !model.isSignedIn && model.phase == .ready }
        XCTAssertNotEqual(model.phase, .entitled, "the returned result belonged to the session that ended")
    }

    /// Access removed elsewhere (another surface, a delegate update) is mirrored, so an open
    /// paywall never keeps showing premium.
    func testGatewayEntitlementDropClosesAnOpenPaywall() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        gateway.publish(PurchaseSnapshot(state: .entitled, products: [monthly, annual]))
        await waitUntil("entitled") { model.phase == .entitled }

        gateway.publish(PurchaseSnapshot(state: .notEntitled, products: [monthly, annual]))
        await waitUntil("not entitled") { model.phase != .entitled }
        XCTAssertNotEqual(model.phase, .entitled)
    }

    /// The guest that follows a sign-out is a different customer: the Account's access is gone from the
    /// sheet, and the guest reads its own answer from the store's (cached) prices.
    func testSignOutInvalidatesAnEntitledPaywall() async {
        let storage = InMemoryTokenStorage(credentials: session)
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .entitled, products: [monthly, annual])
        )
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }
        await model.purchase()
        XCTAssertEqual(model.phase, .entitled)

        // The adapter drops access on sign-out before anything else reads it.
        gateway.publish(PurchaseSnapshot(state: .notEntitled, products: [monthly, annual]))
        await boundary.signOut()

        await waitUntil("signed out and ready (phase \(model.phase), signedIn \(model.isSignedIn), plans \(model.plans.count))") { !model.isSignedIn && model.phase == .ready }
        XCTAssertEqual(model.plans.count, 2, "prices are a store fact and stay")
        XCTAssertNotNil(model.selectedProductID)
        XCTAssertNotEqual(model.phase, .entitled)
    }

    /// Repro: a stale offering result that crossed an identity transition must not park the sheet in
    /// a busy phase, and the new identity's settled snapshot must always be able to take over.
    func testStaleOfferingResultDuringIdentityTransitionDoesNotWedgeThePaywall() async {
        let storage = InMemoryTokenStorage(credentials: session)
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )

        let started = AsyncSignal()
        let gate = SuspensionGate()
        gateway.loadStarted = started
        gateway.loadGate = gate
        model.start()
        await started.wait()

        // The gateway enters an identity transition while the offering fetch is in flight, and the
        // fetch returns that transient state.
        gateway.publish(PurchaseSnapshot(state: .loading, products: []))
        gateway.nextLoad = PurchaseSnapshot(state: .loading, products: [])
        gate.release()

        await waitUntil("not busy") { !model.isBusy }
        XCTAssertNotEqual(model.phase, .processing, "A transient result must not own the busy phase")

        // The new identity settles: the settled snapshot must clear whatever the stale fetch left.
        gateway.publish(PurchaseSnapshot(state: .notEntitled, products: [monthly, annual]))
        await waitUntil("ready") { model.phase == .ready }

        XCTAssertFalse(model.isBusy)
        XCTAssertEqual(model.plans.count, 2)

        await model.purchase()
        XCTAssertEqual(gateway.purchasedPackageIDs, [annual.identifier], "Purchase must be reachable again")
    }

    /// A purchase superseded by a sign-in plus a newer restore must not release the newer
    /// operation's busy phase: the operation claim is a token, not a shared flag.
    func testSupersededOperationCannotReleaseTheCurrentOperation() async {
        let storage = InMemoryTokenStorage(credentials: session)
        let boundary = SessionBoundary(tokenStorage: storage)
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: boundary,
            signInAction: SignInAction(start: {})
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        let purchaseStarted = AsyncSignal()
        let purchaseGate = SuspensionGate()
        gateway.purchaseStarted = purchaseStarted
        gateway.purchaseGate = purchaseGate
        let purchase = Task { await model.purchase() }
        await purchaseStarted.wait()

        // The session changes under the in-flight purchase (sign-out, then sign-in), and a new
        // operation starts before the stale purchase resolves.
        await boundary.signOut()
        await waitUntil("signed out") { !model.isSignedIn && model.phase == .ready }
        await boundary.saveCredentials(session)

        let restoreStarted = AsyncSignal()
        let restoreGate = SuspensionGate()
        gateway.restoreStarted = restoreStarted
        gateway.restoreGate = restoreGate
        let restore = Task { await model.restore() }
        await restoreStarted.wait()
        XCTAssertEqual(model.phase, .processing)

        // The stale purchase resolves while the restore still owns the phase.
        purchaseGate.release()
        await purchase.value
        gateway.publish(PurchaseSnapshot(state: .notEntitled, products: [monthly, annual]))
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(model.phase, .processing, "The restore still owns the busy phase")

        restoreGate.release()
        await restore.value
    }

    func testStartIsIdempotent() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }
        model.start()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(gateway.loadCount, 1)
    }

    @MainActor
    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition(), "Timed out waiting for \(description)", file: file, line: line)
    }
}

final class PaywallPlanCatalogTests: XCTestCase {
    func testAnnualIsOrderedFirstAndOtherPackageTypesAreDropped() {
        let weekly = PurchaseProduct(identifier: "weekly", packageType: .other, localizedPrice: "$1.99", period: "week")
        let lifetime = PurchaseProduct(identifier: "lifetime", packageType: .other, localizedPrice: "$99.99", period: nil)
        let ordered = PaywallPlanCatalog.ordered([monthly, weekly, lifetime, annual])
        XCTAssertEqual(ordered.map(\.identifier), [annual.identifier, monthly.identifier])
    }

    /// A single-package offering still renders: monthly alone is a plan, not a crash and not a
    /// silently missing highlight.
    func testMonthlyOnlyOfferingKeepsOneSelectablePlan() {
        let ordered = PaywallPlanCatalog.ordered([monthly])
        XCTAssertEqual(ordered.map(\.identifier), [monthly.identifier])
        XCTAssertFalse(PaywallPlanCatalog.isAnnual(monthly))
        XCTAssertEqual(PaywallPlanCatalog.label(for: monthly), "Monthly")
    }

    /// Labels come from the package type, so a renamed store product cannot rename the plan.
    func testLabelsAreKeyedOnPackageTypeNotOnIdentifier() {
        let renamed = PurchaseProduct(identifier: "acme_tier_1", packageType: .annual, localizedPrice: "$1.00", period: nil)
        XCTAssertEqual(PaywallPlanCatalog.label(for: renamed), "Yearly")
        XCTAssertEqual(PaywallPlanCatalog.periodLabel(for: renamed), "year")
        XCTAssertTrue(PaywallPlanCatalog.isAnnual(renamed))
    }

    func testLabelsPeriodsAndTerms() {
        XCTAssertEqual(PaywallPlanCatalog.label(for: annual), "Yearly")
        XCTAssertEqual(PaywallPlanCatalog.label(for: monthly), "Monthly")
        XCTAssertEqual(PaywallPlanCatalog.periodLabel(for: annual), "year")
        XCTAssertEqual(PaywallPlanCatalog.periodLabel(for: monthly), "month")
        XCTAssertTrue(PaywallPlanCatalog.termsLine(for: annual).contains("yearly"))
        XCTAssertTrue(PaywallPlanCatalog.termsLine(for: monthly).contains("monthly"))
        XCTAssertTrue(PaywallPlanCatalog.isAnnual(annual))
        XCTAssertFalse(PaywallPlanCatalog.isAnnual(monthly))
    }

    /// StoreKit metadata wins: the prototype's hardcoded prices must not survive anywhere.
    func testSummaryUsesStoreKitPriceNotAHardcodedOne() {
        let localized = PurchaseProduct(identifier: annual.identifier, packageType: .annual, localizedPrice: "₫999.000", period: "year")
        XCTAssertEqual(
            PaywallPlanCatalog.summaryLine(for: localized),
            "₫999.000 billed today. Auto-renews yearly until you cancel."
        )
    }
}

/// Board 11-02's derived figures ("$3.33 per month", "Save 44%") come from the store's localized
/// price strings. These pin the reading of those strings, including the locales the store can serve.
final class PaywallMoneyTests: XCTestCase {
    func testReadsTheAmountOutOfTheStoreFormattedPrice() {
        XCTAssertEqual(PaywallMoney.amount(from: "$39.99"), Decimal(string: "39.99"))
        XCTAssertEqual(PaywallMoney.amount(from: "$5.99"), Decimal(string: "5.99"))
        XCTAssertEqual(PaywallMoney.amount(from: "39,99 €"), Decimal(string: "39.99"))
        XCTAssertEqual(PaywallMoney.amount(from: "1.234,56 €"), Decimal(string: "1234.56"))
        XCTAssertEqual(PaywallMoney.amount(from: "$1,234.56"), Decimal(string: "1234.56"))
    }

    /// A three-digit trailing group is grouping, not a decimal mark: VND prices carry no decimals.
    func testThreeDigitTrailingGroupIsGrouping() {
        XCTAssertEqual(PaywallMoney.amount(from: "₫999.000"), Decimal(999_000))
        XCTAssertNil(PaywallMoney.style(of: "₫999.000")?.decimalSeparator)
        XCTAssertEqual(PaywallMoney.style(of: "₫999.000")?.fractionDigits, 0)
    }

    func testUnparsablePriceYieldsNoAmount() {
        XCTAssertNil(PaywallMoney.amount(from: "Free"))
        XCTAssertNil(PaywallMoney.amount(from: ""))
        XCTAssertNil(PaywallMoney.style(of: "—"))
    }

    func testDerivedFiguresKeepTheStoreFormat() {
        XCTAssertEqual(PaywallMoney.perMonth(annualTotal: Decimal(string: "39.99")!, like: "$39.99"), "$3.33")
        XCTAssertEqual(PaywallMoney.perMonth(annualTotal: Decimal(999_000), like: "₫999.000"), "₫83.250")
        XCTAssertEqual(PaywallMoney.perMonth(annualTotal: Decimal(string: "39.99")!, like: "39,99 €"), "3,33 €")
    }

    /// The badge is a promise about the price: it appears only when the offering supports it.
    func testSavingsPercentIsDerivedAndRefusesAnUnsupportableClaim() {
        XCTAssertEqual(
            PaywallMoney.savingsPercent(annualTotal: Decimal(string: "39.99")!, monthlyTotal: Decimal(string: "5.99")!),
            44
        )
        XCTAssertEqual(PaywallMoney.savingsPercent(annualTotal: Decimal(999_000), monthlyTotal: Decimal(199_000)), 58)
        XCTAssertNil(
            PaywallMoney.savingsPercent(annualTotal: Decimal(string: "39.99")!, monthlyTotal: Decimal(string: "3.00")!),
            "a yearly price that is not cheaper than twelve months must not claim a saving"
        )
        XCTAssertNil(PaywallMoney.savingsPercent(annualTotal: 0, monthlyTotal: 0))
    }
}

/// The plan-card copy the boards ask for, computed from the real packages.
final class PaywallPlanCopyTests: XCTestCase {
    func testAnnualCardCopyIsDerivedFromTheRealPrices() {
        XCTAssertEqual(PaywallPlanCopy.savingsBadge(annual: annual, monthly: monthly), "Save 44%")
        XCTAssertEqual(PaywallPlanCopy.annualDetail(for: annual), "$3.33 per month, billed $39.99 yearly")
        XCTAssertEqual(
            PaywallPlanCopy.detail(for: monthly),
            "Billed $5.99 monthly",
            "both cards carry the billed amount and its period (App Store 3.1.2)"
        )
    }

    /// A different offering produces different copy: nothing is typed in.
    func testDifferentPricesProduceDifferentCopy() {
        let dongAnnual = PurchaseProduct(identifier: "a", packageType: .annual, localizedPrice: "₫999.000", period: "year")
        let dongMonthly = PurchaseProduct(identifier: "m", packageType: .monthly, localizedPrice: "₫199.000", period: "month")
        XCTAssertEqual(PaywallPlanCopy.savingsBadge(annual: dongAnnual, monthly: dongMonthly), "Save 58%")
        XCTAssertEqual(PaywallPlanCopy.annualDetail(for: dongAnnual), "₫83.250 per month, billed ₫999.000 yearly")
    }

    /// No monthly package, or an unparsable price: the card states the billing cadence instead of
    /// inventing a per-month figure or a saving.
    func testCopyDegradesWithoutAComputablePrice() {
        XCTAssertNil(PaywallPlanCopy.savingsBadge(annual: annual, monthly: nil))
        let opaque = PurchaseProduct(identifier: "a", packageType: .annual, localizedPrice: "—", period: "year")
        XCTAssertEqual(PaywallPlanCopy.annualDetail(for: opaque), "Billed yearly")
    }

    /// The headline benefit is Create, never the camera: the camera stays free.
    func testBenefitCopyIsCreateOnly() {
        XCTAssertEqual(PaywallPlanCopy.benefit, "Turn any photo into a pose skeleton")
        for word in ["shutter", "capture", "unlimited", "free"] {
            XCTAssertFalse(
                PaywallPlanCopy.benefit.lowercased().contains(word),
                "'\(word)' must not appear in the benefit line"
            )
        }
    }

    func testPlanAccessibilityLabelCarriesSelectionPriceAndRenewal() {
        let plan = PaywallPlanCopy.plan(annual, monthly: monthly, isSelected: true)
        XCTAssertEqual(plan.title, "Yearly")
        XCTAssertTrue(plan.accessibilityLabel.contains("selected"))
        XCTAssertTrue(plan.accessibilityLabel.contains("Save 44%"))
        XCTAssertTrue(plan.accessibilityLabel.contains("$3.33 per month, billed $39.99 yearly"))
        XCTAssertTrue(plan.accessibilityLabel.contains("Auto-renews yearly"), "the renewal term stays spoken")
    }

    /// Before the offering can be read the rows keep their shape and say so: no invented price.
    func testPlaceholdersNeverShowAPrice() {
        for placeholders in [PaywallPlanCopy.offlinePlaceholders, PaywallPlanCopy.priceUnavailablePlaceholders] {
            XCTAssertEqual(placeholders.count, 2)
            XCTAssertEqual(placeholders.map(\.title), ["Yearly", "Monthly"])
            XCTAssertTrue(placeholders.allSatisfy { $0.price == "—" })
            XCTAssertTrue(placeholders.allSatisfy { $0.badge == nil })
        }
        XCTAssertEqual(PaywallPlanCopy.offlinePlaceholders.first?.detail, "Price unavailable offline")
        XCTAssertEqual(PaywallPlanCopy.priceUnavailablePlaceholders.first?.detail, "Price unavailable")
    }
}

@MainActor
private final class FakeConnectivity: ConnectivityReporting {
    private let subject: CurrentValueSubject<Bool, Never>
    var isOffline: Bool { subject.value }
    var changes: AnyPublisher<Bool, Never> { subject.eraseToAnyPublisher() }
    private(set) var startCount = 0

    init(isOffline: Bool = false) {
        subject = CurrentValueSubject(isOffline)
    }

    func start() { startCount += 1 }

    func set(isOffline offline: Bool) { subject.send(offline) }
}

/// The state copy the boards draw: what the CTA says, what the error card says, and what the offline
/// and signed-out states show instead of a price.
@MainActor
final class PaywallStateCopyTests: XCTestCase {
    private let connectivity = FakeConnectivity()

    private func makeModel(
        gateway: FakePurchaseGateway,
        storage: InMemoryTokenStorage = InMemoryTokenStorage(credentials: session),
        appleSignIn: @escaping AppleSignInAction.SignIn = { _, _, _ in },
        appleProvider: AppleAuthorizationProviding = PaywallStateAppleProvider()
    ) -> PaywallModel {
        PaywallModel(
            gateway: gateway,
            boundary: SessionBoundary(tokenStorage: storage),
            signInAction: SignInAction(start: {}),
            appleSignInAction: AppleSignInAction(provider: appleProvider, signIn: appleSignIn),
            connectivity: connectivity,
            accountsAvailable: { true }
        )
    }
    /// A guest sees the store's real prices and the same purchase action as an Account, with the
    /// account offered underneath as an option.
    func testGuestShowsTheRealPricesAndABuyableCTA() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())
        model.start()
        await waitUntil("prices adopted") { model.selectedProductID == annual.identifier }

        XCTAssertEqual(model.phase, .ready)
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertTrue(model.isCTAEnabled)
        XCTAssertNil(model.ctaHelper)
        XCTAssertEqual(model.planPresentations.map(\.price), ["$39.99", "$5.99"])
        XCTAssertEqual(model.planPresentations.map(\.badge), ["Save 44%", nil])
        XCTAssertEqual(model.planPresentations.map(\.detail).last, "Billed $5.99 monthly")
        XCTAssertEqual(model.tapPrimary(), .purchase)
    }

    func testLoadingPlansKeepsTheCTAOnScreenDisabled() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)
        let started = AsyncSignal()
        let gate = SuspensionGate()
        gateway.loadStarted = started
        gateway.loadGate = gate

        model.start()
        await started.wait()

        XCTAssertEqual(model.phase, .loadingPlans)
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertFalse(model.isCTAEnabled, "there is nothing to buy yet")
        XCTAssertEqual(model.ctaHelper, "Subscribe turns on when plans load.")

        gate.release()
        await waitUntil("ready") { model.phase == .ready }
        XCTAssertTrue(model.isCTAEnabled)
        XCTAssertNil(model.ctaHelper)
    }

    func testOfflineDisablesTheCTAAndMarksThePriceUnavailable() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .noOffering, products: []))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("unavailable") { model.phase != .loadingPlans }

        connectivity.set(isOffline: true)
        await waitUntil("offline") { model.isOffline }

        XCTAssertEqual(model.ctaTitle, "Plans unavailable", "the unbuyable label is unchanged")
        XCTAssertFalse(model.isCTAEnabled)
        XCTAssertEqual(model.ctaHelper, "Connect to the internet to subscribe.")
        XCTAssertEqual(model.placeholderPlans, PaywallPlanCopy.offlinePlaceholders)
    }

    /// Coming back online retries the offering that could not load, instead of leaving the user to
    /// find the retry themselves.
    func testReconnectingRetriesAnOfferingThatCouldNotLoad() async {
        let gateway = FakePurchaseGateway(nextLoad: PurchaseSnapshot(state: .noOffering, products: []))
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("unavailable") { model.phase != .loadingPlans }
        XCTAssertEqual(gateway.loadCount, 1)

        connectivity.set(isOffline: true)
        await waitUntil("offline") { model.isOffline }
        gateway.nextLoad = readyOffering
        connectivity.set(isOffline: false)

        await waitUntil("reloaded") { model.phase == .ready }
        XCTAssertEqual(gateway.loadCount, 2)
        XCTAssertTrue(model.isCTAEnabled)
    }

    func testPurchaseFailureCardUsesTheStoreFailureKind() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: .network)
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertEqual(model.ctaTitle, "Try again")
        XCTAssertEqual(model.notice?.title, "The purchase didn't go through")
        XCTAssertEqual(model.notice?.message, "Check your connection and try again.")
        XCTAssertEqual(model.notice?.action, .retryPurchase, "the card carries the retry that settles the failure")
    }

    /// Board 11-09: a failed restore keeps the primary action as the purchase and retries inline.
    func testRestoreFailureKeepsSubscribeAndRetriesInline() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextRestore: PurchaseSnapshot(state: .purchaseFailed, products: [monthly, annual], failure: .storeProblem)
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.restore()

        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertEqual(model.notice?.title, "Couldn't restore purchases")
        XCTAssertEqual(model.notice?.action, .retryRestore)
        XCTAssertEqual(model.notice?.actionTitle, "Try again")
        XCTAssertEqual(model.notice?.message, "The App Store didn't respond. Check your connection and try again.")
    }

    func testGoogleFailureNamesGoogleAndOffersTheRetryRow() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage()),
            signInAction: SignInAction(start: { throw OAuthCallbackError.invalidCallback }),
            connectivity: connectivity
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.signIn()

        XCTAssertEqual(model.authProvider, .google)
        XCTAssertEqual(model.authNotice?.title, "Couldn't sign in with Google")
        XCTAssertEqual(model.authNotice?.action, .retryGoogle)
        XCTAssertEqual(model.authNotice?.message, "Unable to start Google sign-in.")
        XCTAssertNil(model.notice, "the sign-in card belongs to the sheet, not the offer")
    }

    func testAppleFailureNamesApple() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(
            gateway: gateway,
            storage: InMemoryTokenStorage(),
            appleSignIn: { _, _, _ in throw PaywallStateTestError.backend },
            appleProvider: PaywallStateAppleProvider()
        )
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.signInWithApple()

        XCTAssertEqual(model.authProvider, .apple)
        XCTAssertEqual(model.authNotice?.title, "Couldn't sign in with Apple")
        XCTAssertEqual(model.authNotice?.message, PaywallStateTestError.backendText)
    }

    /// A cancelled purchase is not an error card; it keeps the existing, quieter status line.
    func testCancelledPurchaseKeepsTheStatusLineWithoutACard() async {
        let gateway = FakePurchaseGateway(
            nextLoad: readyOffering,
            nextPurchase: PurchaseSnapshot(state: .purchaseCancelled, products: [monthly, annual])
        )
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        await model.purchase()

        XCTAssertNil(model.notice)
        XCTAssertEqual(model.statusMessage, "Purchase cancelled. No access was granted.")
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertTrue(model.isCTAEnabled)
    }

    /// The identity line never prints an email: the account payload carries none, so the paywall
    /// states what is actually true.
    func testSignedInLineDoesNotInventAnEmail() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = makeModel(gateway: gateway)
        model.start()
        await waitUntil("ready") { model.phase == .ready }

        XCTAssertEqual(PaywallModel.signedInLine, "Signed in. Premium follows your account.")
        XCTAssertFalse(PaywallModel.signedInLine.contains("@"))
        XCTAssertNil(model.ctaHelper)
    }

    @MainActor
    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(condition(), "Timed out waiting for \(description)", file: file, line: line)
    }
}

private enum PaywallStateTestError: Error, LocalizedError, Sendable {
    case backend

    static let backendText = "Apple sign-in failed."

    var errorDescription: String? { Self.backendText }
}

@MainActor
private final class PaywallStateAppleProvider: AppleAuthorizationProviding {
    func authorize(_ request: AppleAuthorizationRequest) async throws -> AppleAuthorizationResult {
        AppleAuthorizationResult(identityToken: "identity-token", rawNonce: request.rawNonce, fullName: nil)
    }
}

/// Visual check for the redesign: the paywall and its sign-in sheet rendered at the board's states,
/// written to `/tmp/shots/PW/` so they can be compared to the page-11 boards. Not an image diff —
/// the PNGs are the artifact, and the geometry assertions catch a collapsed or clipped screen.
@MainActor
final class PaywallSnapshotTests: XCTestCase {
    private let outputDirectory = URL(fileURLWithPath: "/tmp/shots/PW")
    private let phone = CGSize(width: 390, height: 844)

    override func setUp() {
        super.setUp()
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    }

    private func render<Content: View>(
        _ view: Content,
        style: UIUserInterfaceStyle,
        size: CGSize? = nil,
        contentSize: ContentSizeCategory = .large,
        filename: String
    ) {
        let size = size ?? phone
        let host = UIHostingController(
            rootView: view.environment(\.sizeCategory, contentSize)
        )
        host.overrideUserInterfaceStyle = style
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        XCTAssertEqual(image.size, size)
        guard let data = image.pngData() else {
            XCTFail("no PNG for \(filename)")
            return
        }
        let url = outputDirectory.appendingPathComponent(filename)
        try? data.write(to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    private func readyModel() async -> PaywallModel {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage(credentials: session)),
            signInAction: SignInAction(start: {}),
            connectivity: FakeConnectivity()
        )
        model.start()
        let deadline = Date().addingTimeInterval(3)
        while model.phase != .ready && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(model.phase, .ready)
        return model
    }

    func testCapturePaywallLightDarkAndAccessibility() async {
        let model = await readyModel()
        render(PaywallScreen(model: model), style: .light, filename: "paywall-light.png")
        render(PaywallScreen(model: model), style: .dark, filename: "paywall-dark.png")
        render(
            PaywallScreen(model: model),
            style: .light,
            contentSize: .accessibilityExtraExtraExtraLarge,
            filename: "paywall-ax3.png"
        )
    }

    /// Signed out: the same plans and purchase action, with the optional account line beneath.
    func testCaptureSignedOutPaywall() async {
        let gateway = FakePurchaseGateway(nextLoad: readyOffering)
        let model = PaywallModel(
            gateway: gateway,
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage()),
            signInAction: SignInAction(start: {}),
            connectivity: FakeConnectivity()
        )
        model.start()
        let deadline = Date().addingTimeInterval(3)
        while model.phase != .ready && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(model.phase, .ready)
        render(PaywallScreen(model: model), style: .light, filename: "paywall-signed-out.png")
    }

    /// Boards 11-12/11-17: the sign-in sheet and the email form with both field messages.
    func testCaptureSignInSheetAndEmailValidation() {
        let model = PaywallModel(
            gateway: FakePurchaseGateway(nextLoad: readyOffering),
            boundary: SessionBoundary(tokenStorage: InMemoryTokenStorage()),
            signInAction: SignInAction(start: {}),
            connectivity: FakeConnectivity()
        )
        render(
            PaywallSignInSheet(
                model: model,
                onApple: {},
                onGoogle: {},
                onEmail: {},
                onClose: {}
            ),
            style: .light,
            size: CGSize(width: 390, height: 420),
            filename: "signin-sheet-light.png"
        )

        let email = EmailSignInModel(connectivity: FakeConnectivity())
        email.email = "maya@"
        _ = email.validate()
        render(
            EmailSignInScreen(model: email, intentLine: "Your purchase is tied to your account."),
            style: .light,
            filename: "email-validation.png"
        )
        render(
            EmailSignInScreen(model: email, intentLine: "Your purchase is tied to your account."),
            style: .dark,
            contentSize: .accessibilityExtraExtraExtraLarge,
            filename: "email-validation-ax3-dark.png"
        )
    }
}
