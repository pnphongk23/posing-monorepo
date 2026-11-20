import XCTest
@testable import iosApp

private final class FlowTokenStorage: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: SessionCredentials?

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

private let annual = ProviderPackage(identifier: "annual", packageType: .annual, localizedPrice: "$39.99")
private let monthly = ProviderPackage(identifier: "monthly", packageType: .monthly, localizedPrice: "$5.99")

/// The real adapter driving the surfaces that read Premium: the paywall, the capture gate and the
/// Settings badge. Only the RevenueCat client is fake, so these prove what the user sees after a
/// purchase and after signing in, not just what the adapter returns.
@MainActor
final class PurchaseEntitlementFlowTests: XCTestCase {
    private struct Surfaces {
        let provider: FakePurchasesProvider
        let adapter: RevenueCatAdapter
        let paywall: PaywallModel
        let gate: PremiumGateModel
    }

    private func makeSurfaces() -> Surfaces {
        let provider = FakePurchasesProvider(packages: [annual, monthly])
        let adapter = RevenueCatAdapter(provider: provider, entitlementID: FakePurchasesProvider.entitlementKey)
        let boundary = SessionBoundary(tokenStorage: FlowTokenStorage())
        let suite = "purchase-flow-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let paywall = PaywallModel(
            gateway: adapter,
            boundary: boundary,
            signInAction: SignInAction(start: {}),
            accountsAvailable: { true },
            invite: PostPurchaseInvite(defaults: defaults)
        )
        let gate = PremiumGateModel(gateway: adapter, boundary: boundary, paywallEnabled: { true })
        return Surfaces(provider: provider, adapter: adapter, paywall: paywall, gate: gate)
    }

    /// A delegate-triggered read that began before the purchase finished lands afterwards. The paywall
    /// keeps its Premium phase and Settings keeps saying Active, with no relaunch and no Restore.
    func testALateReadFromBeforeThePurchaseLeavesEveryPremiumSurfaceActive() async {
        let s = makeSurfaces()
        s.gate.start()
        s.paywall.start()
        await waitUntil("paywall ready") { s.paywall.phase == .ready }

        let started = AsyncSignal()
        let held = SuspensionGate()
        s.provider.customerInfoStarted = started
        s.provider.customerInfoGate = held
        let lateRead = Task { await s.adapter.refreshSnapshot() }
        await started.wait()

        s.provider.entitledAccounts = [FakePurchasesProvider.anonymousID]
        await s.paywall.purchase()
        held.release()
        _ = await lateRead.value
        // The surfaces mirror the gateway on their own turn; give a wrongly delivered push time to land.
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(s.paywall.phase, .entitled, "the sheet must not fall back to the Unlock button")
        XCTAssertEqual(s.gate.entitlement, .entitled)
        XCTAssertEqual(AccountPremiumStatus.resolve(entitlement: s.gate.entitlement, isSignedIn: false), .active)
    }

    /// Signing in after a guest purchase, as an Account RevenueCat already has (so nothing aliases):
    /// Premium shows without a Restore tap.
    func testSigningInAfterAGuestPurchaseShowsPremiumWithoutRestore() async {
        let s = makeSurfaces()
        s.gate.start()
        await waitUntil("gate reads the stored session") { s.gate.isSessionResolved }
        _ = await s.adapter.loadOffering()
        s.provider.entitledAccounts = [FakePurchasesProvider.anonymousID]
        s.provider.syncGrantsLiveIdentity = true
        let bought = await s.adapter.purchase(packageID: "annual")
        XCTAssertEqual(bought.state, .entitled)

        await s.adapter.linkAccount("account-b")

        XCTAssertEqual(s.provider.syncCalls, 1)
        XCTAssertEqual(s.provider.restoreCalls, 0, "no Restore")
        XCTAssertEqual(s.gate.entitlement, .entitled)
        XCTAssertEqual(AccountPremiumStatus.resolve(entitlement: s.gate.entitlement, isSignedIn: true), .active)
    }

    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 5,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTFail("timed out waiting for \(description)")
    }
}
