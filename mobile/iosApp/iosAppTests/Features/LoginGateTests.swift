import XCTest
@testable import iosApp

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

private let storedSession = SessionCredentials(accessToken: "access", refreshToken: "refresh")

/// Who gets the sign-in screen. The rule is pure so every row of the decision is one line.
final class LoginGateRuleTests: XCTestCase {
    func testNoSessionNeedsTheGate() {
        XCTAssertTrue(LoginGateRule.needsSignIn(accountSwitch: .enabled, hasSession: false))
    }

    func testAStoredSessionGoesStraightToTheApp() {
        XCTAssertFalse(LoginGateRule.needsSignIn(accountSwitch: .enabled, hasSession: true))
    }

    /// With `account_enabled` off there is no account surface to sign in with: a gate would lock every
    /// user out of the app, so the switch stays a real rollback.
    func testTheKillSwitchOffSkipsTheGate() {
        XCTAssertFalse(LoginGateRule.needsSignIn(accountSwitch: .disabled, hasSession: false))
        XCTAssertFalse(LoginGateRule.needsSignIn(accountSwitch: .disabled, hasSession: true))
    }

    /// A fresh install has no config yet. Reading that as "off" would paint the whole app first and
    /// swap the gate in when the config lands.
    func testAnUnknownSwitchIsNotTheSwitchBeingOff() {
        XCTAssertTrue(LoginGateRule.needsSignIn(accountSwitch: .unknown, hasSession: false))
        XCTAssertFalse(LoginGateRule.needsSignIn(accountSwitch: .unknown, hasSession: true))
    }

    func testTheSwitchStateFollowsTheConfig() {
        let config = AppConfig()
        XCTAssertEqual(LoginGateRule.AccountSwitch(config), .unknown)
        config.applyAccountFeatureEnabled(true)
        XCTAssertEqual(LoginGateRule.AccountSwitch(config), .unknown, "a default is not an answer")
        config.markAccountFeatureKnown()
        XCTAssertEqual(LoginGateRule.AccountSwitch(config), .enabled)
        config.applyAccountFeatureEnabled(false)
        XCTAssertEqual(LoginGateRule.AccountSwitch(config), .disabled)
    }
}

@MainActor
final class LoginGateModelTests: XCTestCase {
    private func makeModel(
        storage: InMemoryTokenStorage,
        accountSwitch: @escaping () -> LoginGateRule.AccountSwitch = { .enabled }
    ) -> (LoginGateModel, SessionBoundary) {
        let boundary = SessionBoundary(tokenStorage: storage)
        return (LoginGateModel(boundary: boundary, accountSwitch: accountSwitch), boundary)
    }

    /// (a) No session: the gate is the very first answer.
    func testNoSessionShowsTheGateFromTheFirstRead() {
        let (model, _) = makeModel(storage: InMemoryTokenStorage())
        XCTAssertTrue(model.needsSignIn)
    }

    /// (b) A stored session opens the app on the first read, before the model has subscribed to
    /// anything: this is what keeps the gate from flashing on a cold start, offline included.
    func testAStoredSessionNeverDrawsTheGate() async {
        let (model, _) = makeModel(storage: InMemoryTokenStorage(credentials: storedSession))
        XCTAssertFalse(model.needsSignIn, "answered synchronously, before start()")
        model.start()
        await Task.yield()
        XCTAssertFalse(model.needsSignIn)
    }

    /// (c) Signing out brings the gate back.
    func testSignOutReturnsToTheGate() async {
        let (model, boundary) = makeModel(storage: InMemoryTokenStorage(credentials: storedSession))
        model.start()
        await waitForSubscription(boundary)

        await boundary.signOut()

        await waitUntil("the gate to return after sign-out") { model.needsSignIn }
    }

    /// (d) A refresh token that fails for good makes the boundary clear the session: same way back.
    func testASessionClearedByAFailedRefreshReturnsToTheGate() async {
        let (model, boundary) = makeModel(storage: InMemoryTokenStorage(credentials: storedSession))
        model.start()
        await waitForSubscription(boundary)

        let refreshed = await boundary.refresh(using: { _ in nil })

        XCTAssertFalse(refreshed)
        await waitUntil("the gate to return after the refresh failed") { model.needsSignIn }
    }

    func testSigningInAtTheGateOpensTheApp() async {
        let (model, boundary) = makeModel(storage: InMemoryTokenStorage())
        model.start()
        await waitForSubscription(boundary)
        XCTAssertTrue(model.needsSignIn)

        await boundary.saveCredentials(storedSession)

        await waitUntil("the app to open after sign-in") { !model.needsSignIn }
    }

    /// (e) The switch is asked at the moment of reading, not cached: it can arrive after launch.
    func testTheKillSwitchIsReadWhenAsked() {
        var current = LoginGateRule.AccountSwitch.enabled
        let (model, _) = makeModel(storage: InMemoryTokenStorage(), accountSwitch: { current })
        XCTAssertTrue(model.needsSignIn)

        current = .disabled

        XCTAssertFalse(model.needsSignIn, "no gate while accounts are switched off")
    }

    /// (h) Signing in at the gate links the RevenueCat customer to the account, so what that account
    /// already owns (a purchase made on another device included) applies right away.
    func testSigningInAtTheGateLinksTheAccountToRevenueCat() async throws {
        let boundary = SessionBoundary(tokenStorage: InMemoryTokenStorage())
        // Configured, unlike the coordinator suite's adapter: `linkAccount` is a no-op while unconfigured.
        let purchases = RevenueCatAdapter(
            provider: FakePurchasesProvider(),
            entitlementID: FakePurchasesProvider.entitlementKey
        )
        let temp = try GateTempDatabase()
        defer { temp.cleanUp() }
        let coordinator = SessionScopeCoordinator(
            boundary: boundary,
            cache: PoseCatalogCacheStore(repository: PoseRepository(database: temp.database)),
            purchases: purchases,
            readAccount: { AccountSummary(id: "account-a", displayName: "A", createdAt: nil) }
        )
        coordinator.start()
        await coordinator.waitUntilSubscribed()
        let gate = LoginGateModel(boundary: boundary, accountSwitch: { .enabled })
        XCTAssertTrue(gate.needsSignIn)

        // The gate's Apple button runs this exact action; only the provider and the API call are fake.
        let apple = AppleSignInModel(action: AppleSignInAction(
            provider: GateAppleProvider(),
            signIn: { _, _, _ in await boundary.saveCredentials(storedSession) }
        ))
        let before = coordinator.fanOutsSettled
        let succeeded = await apple.signIn()
        await coordinator.waitUntilSettled(after: before + 1)

        XCTAssertTrue(succeeded)
        XCTAssertEqual(purchases.linkedAccountID, "account-a")
    }

    // MARK: - helpers

    private func waitForSubscription(_ boundary: SessionBoundary, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await boundary.subscriberCountForTests() > 0 { return }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTFail("the gate never subscribed to the session boundary")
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

private final class GateAppleProvider: AppleAuthorizationProviding, @unchecked Sendable {
    @MainActor
    func authorize(_ request: AppleAuthorizationRequest) async throws -> AppleAuthorizationResult {
        AppleAuthorizationResult(identityToken: "identity-token", rawNonce: request.rawNonce, fullName: nil)
    }
}

private final class GateTempDatabase {
    let root: URL
    let database: AppDatabase

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("login-gate-\(UUID().uuidString)", isDirectory: true)
        database = try AppDatabase(
            location: AppDatabaseLocation(url: root.appendingPathComponent("aipose.db"), kind: .freshInstall)
        )
    }

    func cleanUp() {
        try? database.pool.close()
        try? FileManager.default.removeItem(at: root)
    }
}
