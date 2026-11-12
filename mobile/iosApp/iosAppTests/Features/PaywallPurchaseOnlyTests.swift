import Combine
import XCTest
@testable import iosApp

/// The paywall is purchase plus Restore and nothing else: signing in happens at the login gate, so
/// no paywall state, copy or control asks for it. These tests pin that, the accessibility ids
/// Maestro/QA query, and the signed-in purchase path.
@MainActor
final class PaywallPurchaseOnlyTests: XCTestCase {
    // MARK: - Identifiers

    func testEveryPaywallIdentifierIsDeclaredOnceAndRenderedFromTheConstants() throws {
        let source = try paywallSource()
        let identifiers = [
            PaywallAccessibilityID.close,
            PaywallAccessibilityID.signInEmail,
            PaywallAccessibilityID.planAnnual,
            PaywallAccessibilityID.planMonthly,
            PaywallAccessibilityID.status,
            PaywallAccessibilityID.retry,
            PaywallAccessibilityID.cta,
            PaywallAccessibilityID.benefit,
            PaywallAccessibilityID.offline,
            PaywallAccessibilityID.notice,
            PaywallAccessibilityID.restore,
            PaywallAccessibilityID.terms,
            PaywallAccessibilityID.privacy,
            PaywallAccessibilityID.autoRenewDisclosure,
            PaywallAccessibilityID.selectedPlanLine,
            PaywallAccessibilityID.accountStatus,
            PaywallAccessibilityID.offerRetry,
            PaywallAccessibilityID.steps,
            PaywallAccessibilityID.planAnnualPerMonth,
            PaywallAccessibilityID.planAnnualSavings,
        ]

        for identifier in identifiers {
            XCTAssertEqual(
                occurrences(of: "\"\(identifier)\"", in: source),
                1,
                "\(identifier) must be declared exactly once, so a query id cannot be shadowed or renamed in place"
            )
        }
        XCTAssertEqual(Set(identifiers).count, identifiers.count, "no id may be reused for two elements")
    }

    func testPlanCardIdentifiersFollowThePackageTypeNotTheStoreID() {
        let annual = PurchaseProduct(identifier: "premium_annual_store", packageType: .annual, localizedPrice: "$39.99", period: "year")
        let monthly = PurchaseProduct(identifier: "premium_monthly_store", packageType: .monthly, localizedPrice: "$5.99", period: "month")
        let other = PurchaseProduct(identifier: "premium_lifetime_store", packageType: .other, localizedPrice: "$99.99", period: nil)

        XCTAssertEqual(PaywallAccessibilityID.plan(annual), "paywall.plan.annual")
        XCTAssertEqual(PaywallAccessibilityID.plan(monthly), "paywall.plan.monthly")
        XCTAssertNotEqual(PaywallAccessibilityID.plan(annual), PaywallAccessibilityID.plan(monthly))
        XCTAssertEqual(
            PaywallAccessibilityID.plan(other),
            PaywallAccessibilityID.plan(monthly),
            "a dropped package type never renders, so it cannot claim the annual card"
        )
    }

    // MARK: - Signed-in purchase path

    /// A signed-in paywall offers the purchase and Restore, and no state that asks to sign in.
    func testSignedInPaywallOffersPurchaseAndRestoreOnly() async {
        let gateway = FakePaywallGateway(nextLoad: offering)
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage(credentials: storedSession))

        model.start()
        await waitUntil("plans ready") { model.phase == .ready }

        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertTrue(model.isCTAEnabled)
        XCTAssertEqual(model.tapPrimary(), .purchase)
        XCTAssertEqual(model.plans.map(\.identifier), ["annual", "monthly"])

        await model.restore()
        XCTAssertEqual(gateway.restoreCount, 1, "Restore reaches the store")
    }

    /// Reaching the paywall without a session (the login gate is off or a session just ended) offers
    /// no purchase: the CTA is disabled and a tap is blocked, so no guest purchase can start.
    func testPaywallWithoutASessionCannotPurchase() async {
        let gateway = FakePaywallGateway(nextLoad: offering)
        let model = makeModel(gateway: gateway, storage: InMemoryTokenStorage())

        model.start()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertFalse(model.isSignedIn)
        XCTAssertFalse(model.isCTAEnabled)
        XCTAssertEqual(model.tapPrimary(), .blocked)
        XCTAssertEqual(model.ctaTitle, PaywallPlanCopy.purchaseCTA)
        XCTAssertEqual(gateway.purchaseCount, 0)
    }

    /// Neither the model nor the screen may carry the old sign-in copy.
    func testNoSignInCopyRemainsOnThePaywallSurface() throws {
        let sources = try ["PaywallScreen.swift", "PaywallModel.swift"].map(paywallSource)
        for source in sources {
            XCTAssertFalse(source.contains("Sign in to subscribe"))
            XCTAssertFalse(source.contains("Sign in first so Premium follows you"))
        }
    }

    // MARK: - Helpers

    private func makeModel(gateway: FakePaywallGateway, storage: InMemoryTokenStorage) -> PaywallModel {
        PaywallModel(gateway: gateway, boundary: SessionBoundary(tokenStorage: storage))
    }

    /// The paywall lives in its own file since the Support split: the ids are declared once there.
    private func paywallSource(_ file: String = "PaywallScreen.swift") throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Features
            .deletingLastPathComponent() // iosAppTests
            .deletingLastPathComponent() // iosApp (project dir)
            .appendingPathComponent("iosApp/Features/Support/\(file)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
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

private let storedSession = SessionCredentials(accessToken: "access", refreshToken: "refresh")

private let annual = PurchaseProduct(identifier: "annual", packageType: .annual, localizedPrice: "$39.99", period: "year")
private let monthly = PurchaseProduct(identifier: "monthly", packageType: .monthly, localizedPrice: "$5.99", period: "month")
private let offering = PurchaseSnapshot(state: .notEntitled, products: [monthly, annual])

@MainActor
private final class FakePaywallGateway: PurchaseGateway {
    private let subject: CurrentValueSubject<PurchaseSnapshot, Never>
    var snapshot: PurchaseSnapshot { subject.value }
    var snapshots: AnyPublisher<PurchaseSnapshot, Never> { subject.eraseToAnyPublisher() }

    private let nextLoad: PurchaseSnapshot
    private(set) var loadCount = 0
    private(set) var restoreCount = 0
    private(set) var purchaseCount = 0

    init(nextLoad: PurchaseSnapshot) {
        self.nextLoad = nextLoad
        self.subject = CurrentValueSubject(PurchaseSnapshot(state: .notEntitled, products: []))
    }

    func loadOffering() async -> PurchaseSnapshot {
        loadCount += 1
        subject.send(nextLoad)
        return nextLoad
    }

    func purchase(packageID: String) async -> PurchaseSnapshot {
        purchaseCount += 1
        return subject.value
    }

    func restore() async -> PurchaseSnapshot {
        restoreCount += 1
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
