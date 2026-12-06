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

    func testTheFailureTitleSaysOfflineOnlyForTheOfflineCopy() {
        XCTAssertEqual(JobDetailCopy.failureTitle(for: OfflineCopy.availableWhenOnline), "You're offline")
        XCTAssertEqual(JobDetailCopy.failureTitle(for: "Pose not found"), "Couldn't load this pose")
        XCTAssertEqual(JobDetailCopy.failureTitle(for: URLError(.secureConnectionFailed).localizedDescription), "Couldn't load this pose")
    }

    func testATlsOrBadReplyFailureIsAnErrorNotOffline() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuide(makeCreatedGuide("p1"), epoch: store.beginAccountScopedOperation())

        for code in [URLError.Code.secureConnectionFailed, .serverCertificateUntrusted, .badServerResponse, .badURL, .cannotParseResponse] {
            XCTAssertFalse(OfflineFailure.isConnectivity(URLError(code)), "\(code)")
            let presenter = makePresenter(temp, store: store) { _ in throw URLError(code) }
            presenter.open(row)
            await presenter.loadTask?.value
            guard case .failed? = presenter.route?.state else { return XCTFail("\(code) must not be served from the kept copy") }
        }
    }

    func testAKeptGuideWithoutASkeletonIsNotShownOffline() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        let listOnly = makeCreatedGuide("p1", name: "Tree")
        let withoutSkeleton = GuidePose(
            poseId: listOnly.poseId, ownerAccountId: nil, name: listOnly.name, description: nil, tags: [],
            difficulty: nil, bodyParts: nil, status: "", originalUrl: nil, skeletonUrl: "",
            thumbnailUrl: listOnly.thumbnailUrl, currentJobId: listOnly.currentJobId,
            createdAt: listOnly.createdAt, updatedAt: listOnly.updatedAt
        )
        _ = await store.cacheCreatedGuide(withoutSkeleton, epoch: store.beginAccountScopedOperation())
        let presenter = makePresenter(temp, store: store) { _ in throw URLError(.notConnectedToInternet) }

        presenter.open(row)
        await presenter.loadTask?.value

        guard case .failed(let message)? = presenter.route?.state else { return XCTFail("a list-only pose has no art to show") }
        XCTAssertEqual(message, OfflineCopy.availableWhenOnline)
    }

    func testTheDeviceCopyIsMadeBeforeTheDetailLeavesLoading() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        var stateWhenKept: JobDetailRoute.State?
        var presenter: JobDetailPresenter!
        presenter = JobDetailPresenter(
            baseURL: baseURL,
            boundary: SessionBoundary(tokenStorage: AccountTokenStorage()),
            cache: store,
            didLoad: { _, _ in
                await Task.yield()
                stateWhenKept = presenter.route?.state
            },
            loadGuide: { _ in makeCreatedGuide("p1", name: "Tree") }
        )

        presenter.open(row)
        await presenter.loadTask?.value

        XCTAssertEqual(stateWhenKept, .loading, "restored art must be in the cache before the first draw")
        guard case .loaded? = presenter.route?.state else { return XCTFail("the guide should load") }
    }

    func testTheDeviceCopyGenerationIsTakenBeforeTheGuideFetch() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let artRoot = FileManager.default.temporaryDirectory.appendingPathComponent("detail-art-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: artRoot) }
        let art = CreatedPoseArtStore(rootDirectory: artRoot)
        let began = art.generation
        var keptWith: Int?
        let presenter = JobDetailPresenter(
            baseURL: baseURL,
            boundary: SessionBoundary(tokenStorage: AccountTokenStorage()),
            cache: makeStore(temp),
            artGeneration: { art.generation },
            didLoad: { _, generation in keptWith = generation },
            loadGuide: { _ in
                // The Account signs out while the guide is on the wire.
                art.removeAll()
                return makeCreatedGuide("p1", name: "Tree")
            }
        )

        presenter.open(row)
        await presenter.loadTask?.value

        XCTAssertEqual(keptWith, began, "a copy begun before the sign-out must carry the older generation and be dropped")
        XCTAssertNotEqual(art.generation, began)
    }

    func testTheSharedLoaderTakesTheEpochBeforeTheRequest() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)

        let pose = try await CreatedGuideLoader.load(poseId: "p1", baseURL: baseURL, cache: store) { _ in
            // The Account changes while the guide is on the wire.
            await store.clearSavedState()
            return makeCreatedGuide("p1", name: "Tree")
        }

        XCTAssertEqual(pose.name, "Tree", "the screen still shows what was fetched")
        let kept = await store.cachedCreatedGuide(id: "p1")
        XCTAssertNil(kept, "a guide fetched for the previous Account must not be kept for the next one")
    }

    func testTheSharedLoaderKeepsTheGuideAndMapsItAgainstTheEndpoint() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)

        let pose = try await CreatedGuideLoader.load(poseId: "p1", baseURL: baseURL, cache: store) { _ in
            makeCreatedGuide("p1", name: "Tree")
        }

        XCTAssertEqual(pose.guideURL?.absoluteString, "https://api.test/poses/p1/skeleton.png")
        let kept = await store.cachedCreatedGuide(id: "p1")
        XCTAssertEqual(kept?.name, "Tree", "a pose opened from the result screen is as available offline as one opened from the list")
    }

    func testTheSharedLoaderPassesTheServersRefusalThrough() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)

        do {
            _ = try await CreatedGuideLoader.load(poseId: "p1", baseURL: baseURL, cache: store) { _ in throw ServerRefusal() }
            XCTFail("a refusal must reach the caller")
        } catch is ServerRefusal {}
        let kept = await store.cachedCreatedGuide(id: "p1")
        XCTAssertNil(kept)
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
        XCTAssertFalse(OfflineFailure.isConnectivity(KingfisherError.responseError(reason: .URLSessionError(error: URLError(.secureConnectionFailed)))),
                       "a TLS failure underneath is a real error")
    }

    // MARK: - Camera outline note

    private let outlineURL = URL(string: "https://api.test/poses/p1/skeleton.png")!

    func testTheCameraOutlineNoteShowsWhenTheLoadFailedForWantOfAConnection() {
        let kinds: [Error] = [
            URLError(.notConnectedToInternet),
            KingfisherError.responseError(reason: .URLSessionError(error: URLError(.networkConnectionLost))),
            KingfisherError.cacheError(reason: .imageNotExisting(key: "k"))
        ]
        for error in kinds {
            var status = GuideOutlineStatus()
            status.loadFailed(error, for: outlineURL)
            XCTAssertTrue(status.showsOfflineNote(for: outlineURL), "\(error)")
        }
    }

    func testTheCameraOutlineNoteStaysHiddenForAnyOtherFailure() {
        let broken = KingfisherError.processorError(reason: .processingFailed(
            processor: DefaultImageProcessor.default, item: .data(Data([1]))
        ))
        let refused = KingfisherError.responseError(reason: .invalidHTTPStatusCode(response: HTTPURLResponse(
            url: URL(string: "https://api.test/x")!, statusCode: 404, httpVersion: nil, headerFields: nil
        )!))
        let tls = KingfisherError.responseError(reason: .URLSessionError(error: URLError(.secureConnectionFailed)))
        for error in [broken, refused, tls] as [Error] {
            var status = GuideOutlineStatus()
            status.loadFailed(error, for: outlineURL)
            XCTAssertFalse(status.showsOfflineNote(for: outlineURL), "\(error)")
        }
    }

    func testTheCameraOutlineNoteClearsOnceTheOutlineLoads() {
        var status = GuideOutlineStatus()
        status.loadFailed(URLError(.notConnectedToInternet), for: outlineURL)
        status.loadSucceeded()
        XCTAssertFalse(status.showsOfflineNote(for: outlineURL))
    }

    func testALaterNonConnectivityFailureReplacesAnEarlierOfflineOne() {
        var status = GuideOutlineStatus()
        status.loadFailed(URLError(.notConnectedToInternet), for: outlineURL)
        status.loadFailed(URLError(.badServerResponse), for: outlineURL)
        XCTAssertFalse(status.showsOfflineNote(for: outlineURL))
    }

    func testTheCameraOutlineNoteDoesNotFollowAnotherPoseOutline() {
        var status = GuideOutlineStatus()
        status.loadFailed(URLError(.notConnectedToInternet), for: outlineURL)
        let other = URL(string: "https://api.test/poses/p2/skeleton.png")!

        XCTAssertTrue(status.showsOfflineNote(for: outlineURL))
        XCTAssertFalse(status.showsOfflineNote(for: other), "a different pose's outline has not failed")
        XCTAssertFalse(status.showsOfflineNote(for: nil))
    }
}
