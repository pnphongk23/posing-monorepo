import XCTest
@testable import iosApp

/// Premium gates Create pose, not the camera: the decision at the Create pose tap, the camera gate that
/// never asks, and what the server's `402` / `429` answers turn into.
@MainActor
final class CreatePaywallTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppConfig.shared.applyExtractPoseEnabled(true)
    }

    override func tearDown() {
        AppConfig.shared.applyExtractPoseEnabled(true)
        super.tearDown()
    }

    private func inputs(
        paywallEnabled: Bool = true,
        purchasesConfigured: Bool = true,
        purchasesLinked: Bool = true,
        entitlement: PurchaseGatewayState = .notEntitled
    ) -> PremiumGateInputs {
        PremiumGateInputs(
            paywallEnabled: paywallEnabled,
            purchasesConfigured: purchasesConfigured,
            purchasesLinked: purchasesLinked,
            entitlement: entitlement
        )
    }

    // MARK: - The gate at Create pose

    func testConfirmedNotEntitledSeesThePaywallAtCreatePose() {
        for state in [PurchaseGatewayState.notEntitled, .expired, .billingRetry, .revoked] {
            XCTAssertTrue(PremiumGate.createPoseNeedsPaywall(inputs(entitlement: state)), "\(state)")
        }
    }

    func testEntitledCreatesWithoutThePaywall() {
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(entitlement: .entitled)))
    }

    /// Only a confirmed "no" may block; booting, offline, unlinked or unsellable builds create as before.
    func testUnknownAnswersNeverBlockCreatePose() {
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(entitlement: .loading)))
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(entitlement: .noOffering)))
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(purchasesLinked: false)))
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(purchasesConfigured: false)))
        XCTAssertFalse(PremiumGate.createPoseNeedsPaywall(inputs(paywallEnabled: false)))
    }

    // MARK: - The camera is free

    func testTheCameraGateNeverAsksForThePaywall() {
        let gate = FreeCameraGate()
        XCTAssertEqual(gate.captureOutcome(cameraReady: true), .capture)
        XCTAssertEqual(gate.captureOutcome(cameraReady: false), .unchanged)
    }

    func testTheRootHandsTheCameraTheFreeGate() throws {
        let root = try source("Features/AppFeatureRoot.swift")
        XCTAssertTrue(root.contains("premiumGate: freeCameraGate"))
        XCTAssertFalse(root.contains("onPremiumRequired"), "the shutter no longer requests the paywall")
        XCTAssertFalse(root.contains("shutterRequested"))
    }

    func testThePaywallTriggerForCreateIsNamedForCreate() {
        XCTAssertEqual(PaywallTrigger.createPose.rawValue, "create_pose")
        XCTAssertNil(PaywallTrigger(rawValue: "shutter"))
    }

    // MARK: - Server answers

    func testPremiumRequiredFromTheServerOpensThePaywall() async {
        let stub = StubSubmit(.failure(JobsError.premiumRequired))
        let model = AddPoseViewModel(jobsService: stub, consentStore: NoSessionConsent())
        fill(model)

        let started = await model.submit()

        XCTAssertFalse(started)
        XCTAssertEqual(model.premiumRequiredCount, 1)
        XCTAssertNil(model.submitError, "the paywall answers a 402, not an error banner")
        XCTAssertEqual(model.name, "Warrior One", "the draft is kept")
    }

    func testQuotaExceededShowsTheLimitAndTheResetDate() async {
        let quota = CreateQuota(limit: 20, used: 20, resetsAt: "2026-12-31T17:00:00.000Z")
        let model = AddPoseViewModel(jobsService: StubSubmit(.failure(JobsError.quotaExceeded(quota))), consentStore: NoSessionConsent())
        fill(model)

        _ = await model.submit()

        XCTAssertEqual(model.premiumRequiredCount, 0)
        let message = try? XCTUnwrap(model.submitError)
        XCTAssertTrue(message?.contains("all 20 new poses") == true, message ?? "nil")
        XCTAssertTrue(message?.contains("More arrive on") == true, message ?? "nil")
        XCTAssertEqual(model.tagsText, "standing", "the draft is kept")
    }

    func testQuotaCopyDegradesWithoutFields() {
        XCTAssertEqual(
            CreateQuotaCopy.limitReached(nil),
            "You've reached this month's limit for new poses."
        )
        XCTAssertEqual(
            CreateQuotaCopy.limitReached(CreateQuota(limit: 20)),
            "You've used all 20 new poses for this month."
        )
    }

    func testQuotaCopyNamesTheResetDay() {
        let utc = TimeZone(identifier: "UTC")!
        let text = CreateQuotaCopy.limitReached(
            CreateQuota(limit: 20, used: 20, resetsAt: "2026-12-31T00:00:00Z"),
            locale: Locale(identifier: "en_US"),
            timeZone: utc
        )
        XCTAssertEqual(text, "You've used all 20 new poses for this month. More arrive on Dec 31, 2026.")
    }

    // MARK: - Error body → JobsError

    func testHTTP402MapsToPremiumRequired() async {
        let error = await submitError(status: 402, body: #"{"error":{"code":"PREMIUM_REQUIRED","message":"Premium required"}}"#)
        XCTAssertEqual(error, .premiumRequired)
    }

    func testHTTP429MapsToQuotaExceededWithQuotaInsideError() async {
        let body = #"{"error":{"code":"CREATE_QUOTA_EXCEEDED","message":"Limit","limit":20,"used":20,"resetsAt":"2026-12-31T00:00:00Z"}}"#
        let error = await submitError(status: 429, body: body)
        XCTAssertEqual(error, .quotaExceeded(CreateQuota(limit: 20, used: 20, resetsAt: "2026-12-31T00:00:00Z")))
    }

    func testHTTP429MapsToQuotaExceededWithQuotaBesideError() async {
        let body = #"{"error":{"code":"CREATE_QUOTA_EXCEEDED","message":"Limit"},"limit":"20","used":"20","resetsAt":"2026-12-31T00:00:00Z"}"#
        let error = await submitError(status: 429, body: body)
        XCTAssertEqual(error, .quotaExceeded(CreateQuota(limit: 20, used: 20, resetsAt: "2026-12-31T00:00:00Z")))
    }

    func testHTTP429WithoutFieldsStillMapsToQuotaExceeded() async {
        let error = await submitError(status: 429, body: #"{"error":{"code":"CREATE_QUOTA_EXCEEDED","message":"Limit"}}"#)
        XCTAssertEqual(error, .quotaExceeded(nil))
    }

    func testBareStatusCodesNeverClaimPremiumOrQuota() async {
        let paid = await submitError(status: 402, body: "")
        let busy = await submitError(status: 429, body: "")
        XCTAssertNotEqual(paid, .premiumRequired)
        XCTAssertEqual(busy, .serverError("Too many requests. Try again in a moment."))
    }

    func testHTTP503MapsToRetryableNotThePaywall() async {
        let error = await submitError(status: 503, body: #"{"error":{"code":"ENTITLEMENT_UNAVAILABLE","message":"x"}}"#)
        XCTAssertEqual(error, .entitlementUnavailable)
    }

    func testEntitlementUnavailableIsARetryableMessageWithoutThePaywall() async {
        let model = AddPoseViewModel(jobsService: StubSubmit(.failure(JobsError.entitlementUnavailable)), consentStore: NoSessionConsent())
        fill(model)

        _ = await model.submit()

        XCTAssertEqual(model.premiumRequiredCount, 0, "an unverifiable subscription is not a paywall")
        XCTAssertEqual(model.submitError, "Can't verify your subscription right now. Try again.")
        XCTAssertTrue(model.isSubmitEnabled, "the button stays live for the retry")
    }

    func testRetryMapsTheSame402And503Answers() async {
        let paid = await retryError(status: 402, body: #"{"error":{"code":"PREMIUM_REQUIRED","message":"x"}}"#)
        let unavailable = await retryError(status: 503, body: #"{"error":{"code":"ENTITLEMENT_UNAVAILABLE","message":"x"}}"#)
        XCTAssertEqual(paid, .premiumRequired)
        XCTAssertEqual(unavailable, .entitlementUnavailable)
    }

    func testOtherCodesStillMapAsBefore() async {
        let image = await submitError(status: 400, body: #"{"error":{"code":"INVALID_IMAGE","message":"x"}}"#)
        XCTAssertEqual(image, .invalidImage)
    }

    // MARK: - Helpers

    private func fill(_ model: AddPoseViewModel) {
        model.selectedImageData = Data("image".utf8)
        model.selectedFileName = "pose.jpg"
        model.name = "Warrior One"
        model.tagsText = "standing"
    }

    private func retryError(status: Int, body: String) async -> JobsError? {
        let service = makeService(status: status, body: body)
        do {
            try await service.retry(id: "j1")
            return nil
        } catch let error as JobsError {
            return error
        } catch {
            return nil
        }
    }

    private func makeService(status: Int, body: String) -> JobsService {
        let storage = MemoryTokenStorage(
            SessionCredentials(accessToken: "test_access", refreshToken: "test_refresh")
        )
        let boundary = SessionBoundary(tokenStorage: storage)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixedStatusURLProtocol.self]
        FixedStatusURLProtocol.response = (status, Data(body.utf8))
        let client = APIClient(baseURL: "https://test.local", session: URLSession(configuration: config), boundary: boundary)
        return JobsService.isolated(api: PoseAPIService(client: client), boundary: boundary)
    }

    private func submitError(status: Int, body: String) async -> JobsError? {
        let service = makeService(status: status, body: body)
        do {
            _ = try await service.submit(image: Data("x".utf8), fileName: "a.jpg", draft: PoseDraft(name: "n", tags: ["t"], description: nil))
            return nil
        } catch let error as JobsError {
            return error
        } catch {
            return nil
        }
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("iosApp").appendingPathComponent(path), encoding: .utf8)
    }
}

private final class StubSubmit: ObservableObject, JobsServing, @unchecked Sendable {
    var inProgress: [JobRow] = []
    var finished: [JobRow] = []
    var activeCount = 0
    var isOffline = false
    var loadState: JobsLoadState = .idle
    private let result: Result<String, Error>

    init(_ result: Result<String, Error>) { self.result = result }

    func refresh() async {}
    func startPolling() {}
    func stopPolling() {}
    func watchJob(id: String) -> AsyncStream<JobWatchEvent> { AsyncStream { $0.finish() } }
    func submit(image: Data, fileName: String, draft: PoseDraft) async throws -> String { try result.get() }
    func retry(id: String) async throws {}
    func hide(id: String) async throws {}
    func getGuide(id: String) async throws -> GuidePose { throw JobsError.notFound }
}

private final class MemoryTokenStorage: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: SessionCredentials?
    init(_ credentials: SessionCredentials) { self.credentials = credentials }
    func saveCredentials(_ credentials: SessionCredentials) { lock.lock(); self.credentials = credentials; lock.unlock() }
    func loadCredentials() -> SessionCredentials? { lock.lock(); defer { lock.unlock() }; return credentials }
    func clearCredentials() { lock.lock(); credentials = nil; lock.unlock() }
}

private final class FixedStatusURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var response: (Int, Data) = (500, Data())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, data) = Self.response
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
