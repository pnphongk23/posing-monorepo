import Kingfisher
import XCTest
@testable import iosApp

private struct ServerRefusal: LocalizedError {
    var errorDescription: String? { "Pose not found" }
}

private final class AccountTokenStorage: TokenStoring, @unchecked Sendable {
    private var credentials: SessionCredentials? = SessionCredentials(accessToken: "a", refreshToken: "b")
    func saveCredentials(_ credentials: SessionCredentials) { self.credentials = credentials }
    func loadCredentials() -> SessionCredentials? { credentials }
    func clearCredentials() { credentials = nil }
}

/// The private pose detail must keep working with the guide request failing: the first successful
/// open keeps the pose, a connectivity failure falls back to it.
@MainActor
final class JobDetailOfflineTests: XCTestCase {
    private let row = JobRow(jobId: "job-p1", name: "Tree", status: .succeeded, poseId: "p1")
    private let baseURL = "https://api.test"

    private func makePresenter(
        _ temp: OfflineTempDatabase,
        store: PoseCatalogCacheStore,
        load: @escaping @MainActor (String) async throws -> GuidePose
    ) -> JobDetailPresenter {
        JobDetailPresenter(
            baseURL: baseURL,
            boundary: SessionBoundary(tokenStorage: AccountTokenStorage()),
            cache: store,
            loadGuide: load
        )
    }

    private func makeStore(_ temp: OfflineTempDatabase) -> PoseCatalogCacheStore {
        PoseCatalogCacheStore(repository: temp.repository, scheduler: DetachedPoseRefreshScheduler())
    }

    func testASuccessfulGuideIsKeptForOffline() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        let presenter = makePresenter(temp, store: store) { _ in makeCreatedGuide("p1", name: "Tree") }

        presenter.open(row)
        await presenter.loadTask?.value

        guard case .loaded(let pose)? = presenter.route?.state else { return XCTFail("the guide should load") }
        XCTAssertEqual(pose.name, "Tree")
        let kept = await store.cachedCreatedGuide(id: "p1")
        XCTAssertEqual(kept?.name, "Tree", "opening online is what makes the pose available offline")
    }

    func testAConnectivityFailureFallsBackToTheKeptGuide() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuide(makeCreatedGuide("p1", name: "Tree"), epoch: store.beginAccountScopedOperation())
        let presenter = makePresenter(temp, store: store) { _ in throw URLError(.notConnectedToInternet) }

        presenter.open(row)
        await presenter.loadTask?.value

        guard case .loaded(let pose)? = presenter.route?.state else {
            return XCTFail("offline with a kept pose must show it, got \(String(describing: presenter.route?.state))")
        }
        XCTAssertEqual(pose.id, "p1")
        XCTAssertEqual(pose.name, "Tree")
        XCTAssertEqual(pose.imageURL?.absoluteString, "https://api.test/poses/p1/original.jpg", "relative paths resolve against the current endpoint")
        XCTAssertEqual(pose.guideURL?.absoluteString, "https://api.test/poses/p1/skeleton.png")
    }

    func testEveryConnectivityFailureCountsAsOffline() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuide(makeCreatedGuide("p1"), epoch: store.beginAccountScopedOperation())

        for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .timedOut, .dataNotAllowed] {
            let presenter = makePresenter(temp, store: store) { _ in throw URLError(code) }
            presenter.open(row)
            await presenter.loadTask?.value
            guard case .loaded? = presenter.route?.state else { return XCTFail("\(code) should fall back to the kept pose") }
        }
    }

    func testOfflineWithNothingKeptSaysSoInsteadOfTheTransportError() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let presenter = makePresenter(temp, store: makeStore(temp)) { _ in throw URLError(.notConnectedToInternet) }

        presenter.open(row)
        await presenter.loadTask?.value

        XCTAssertEqual(
            presenter.route?.state,
            .failed("Available when you're back online."),
            "the screen must not show 'Could not connect to the server'"
        )
    }

    /// A refusal is the server's answer, not missing connectivity: serving a stale copy of a pose the
    /// server says is gone would be wrong.
    func testAServerRefusalIsNotMaskedByTheKeptGuide() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuide(makeCreatedGuide("p1"), epoch: store.beginAccountScopedOperation())
        let presenter = makePresenter(temp, store: store) { _ in throw ServerRefusal() }

        presenter.open(row)
        await presenter.loadTask?.value

        XCTAssertEqual(presenter.route?.state, .failed("Pose not found"))
    }

    func testRetryAfterReconnectingLoadsTheLiveGuide() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        var online = false
        let presenter = makePresenter(temp, store: makeStore(temp)) { _ in
            if online { return makeCreatedGuide("p1", name: "Tree") }
            throw URLError(.notConnectedToInternet)
        }
        presenter.open(row)
        await presenter.loadTask?.value
        guard case .failed? = presenter.route?.state else { return XCTFail("first open is offline") }

        online = true
        presenter.retry()
        await presenter.loadTask?.value

        guard case .loaded(let pose)? = presenter.route?.state else { return XCTFail("retry should load once online") }
        XCTAssertEqual(pose.name, "Tree")
    }

    func testTheKeptGuideIsGoneAfterASessionChange() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuide(makeCreatedGuide("p1"), epoch: store.beginAccountScopedOperation())
        await store.clearSavedState()
        let presenter = makePresenter(temp, store: store) { _ in throw URLError(.notConnectedToInternet) }

        presenter.open(row)
        await presenter.loadTask?.value

        guard case .failed? = presenter.route?.state else { return XCTFail("another account must not see the previous account's pose") }
    }

    /// The photo viewer, the camera outline and the private detail share one definition of "offline".
    func testOnlyAMissingConnectionCountsAsOfflineForImages() {
        let offline = KingfisherError.responseError(reason: .URLSessionError(error: URLError(.notConnectedToInternet)))
        let cacheOnly = KingfisherError.cacheError(reason: .imageNotExisting(key: "k"))
        let refused = KingfisherError.responseError(reason: .invalidHTTPStatusCode(response: HTTPURLResponse(
            url: URL(string: "https://api.test/x")!, statusCode: 404, httpVersion: nil, headerFields: nil
        )!))
        let broken = KingfisherError.processorError(reason: .processingFailed(
            processor: DefaultImageProcessor.default, item: .data(Data([1]))
        ))

        XCTAssertTrue(OfflineFailure.isConnectivity(offline))
        XCTAssertTrue(OfflineFailure.isConnectivity(cacheOnly))
        XCTAssertTrue(OfflineFailure.isConnectivity(URLError(.timedOut)))
        XCTAssertFalse(OfflineFailure.isConnectivity(URLError(.cancelled)))
        XCTAssertFalse(OfflineFailure.isConnectivity(refused), "a 404 keeps the viewer's own copy")
        XCTAssertFalse(OfflineFailure.isConnectivity(broken), "a broken file is not a connection problem")
    }
}
