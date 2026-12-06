import Combine
import XCTest
@testable import iosApp

/// Guest Save end to end below the views: where a save goes, what the guest's Saved reads, and what a
/// session change does to it (TC-SAV-017, 018, 023, 026, 027, 028, 030).
@MainActor
final class PoseSessionBookmarkTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("guest-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> GuestSavedStore {
        GuestSavedStore(fileURL: directory.appendingPathComponent("guest-saved.json"))
    }

    private func community(_ id: String) -> CommunityPose {
        try! JSONDecoder().decode(
            CommunityPose.self,
            from: Data("""
            {"poseId":"\(id)","name":"Pose \(id)","skeletonUrl":"/s-\(id).png","thumbnailUrl":"/t-\(id).jpg","status":"published"}
            """.utf8)
        )
    }

    // MARK: where a save goes

    func testGuestSaveGoesToTheDeviceAndNeverToTheServer() async throws {
        let api = SpyBookmarkService()
        let store = makeStore()
        let service = PoseSessionBookmarkService(isSignedIn: { false }, account: api, guest: store)

        try await service.savePose(pose: GuestSavedStoreTests.pose("a"))

        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, ["a"])
        XCTAssertEqual(api.calls, [], "a guest has no account to call")
    }

    func testGuestUnsaveRemovesFromTheDeviceOnly() async throws {
        let api = SpyBookmarkService()
        let store = makeStore()
        try! await store.add(GuestSavedStoreTests.pose("a"))
        let service = PoseSessionBookmarkService(isSignedIn: { false }, account: api, guest: store)

        try await service.unsavePose(poseId: "a")

        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, [])
        XCTAssertEqual(api.calls, [])
    }

    func testSignedInSaveGoesToTheAccountAndLeavesTheGuestCopyAlone() async throws {
        let api = SpyBookmarkService()
        let store = makeStore()
        let service = PoseSessionBookmarkService(isSignedIn: { true }, account: api, guest: store)

        try await service.savePose(pose: GuestSavedStoreTests.pose("a"))

        XCTAssertEqual(api.calls, ["save:a"])
        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, [], "an account's save is never copied to the guest's device")
    }

    func testSignedInSaveOrUnsaveRetiresTheGuestCopyOfThatPose() async throws {
        // A pose still waiting to merge: once the account decides about it, the account is the truth.
        let api = SpyBookmarkService()
        let store = makeStore()
        try await store.add(GuestSavedStoreTests.pose("a"))
        try await store.add(GuestSavedStoreTests.pose("b"))
        let service = PoseSessionBookmarkService(isSignedIn: { true }, account: api, guest: store)

        try await service.savePose(pose: GuestSavedStoreTests.pose("a"))
        try await service.unsavePose(poseId: "b")

        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, [], "an unsave on the account must not be undone by a later merge of the old guest copy")
        XCTAssertEqual(api.calls, ["save:a", "unsave:b"])
    }

    func testGuestSaveThatCannotBeWrittenIsReportedByTheModel() async throws {
        let blocker = directory.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let store = GuestSavedStore(fileURL: blocker.appendingPathComponent("guest-saved.json"))
        let service = PoseSessionBookmarkService(isSignedIn: { false }, account: SpyBookmarkService(), guest: store)
        let model = PosesViewModel(service: StaticPoseService(rows: []), bookmarkService: service)
        let pose = GuestSavedStoreTests.pose("a")

        let outcome = await model.toggleSaved(for: pose)

        guard case .failed = outcome else { return XCTFail("expected a failure, got \(outcome)") }
        XCTAssertFalse(model.savedState(for: pose))
    }

    func testSignOutShowsTheGuestListNotTheAccountOne() async {
        let boundary = SessionBoundary(tokenStorage: GuestMergeSignedInStorage())
        let remote = RecordingRemote()
        remote.savedItems = [community("x")]
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { await boundary.hasStoredSession() }, guestStore: makeStore()
        )
        let model = PosesViewModel(service: adapter, boundary: boundary, debounceNanoseconds: 1_000_000)
        model.filter = .saved
        model.cancelPendingSearch()
        await model.load()
        XCTAssertEqual(model.state.rows.map(\.id), ["x"], "signed in: the account's saved pose")

        await boundary.signOut()
        model.filter = .saved
        await model.load()

        XCTAssertEqual(model.state.rows.map(\.id), [], "signed out: the device's list, which is empty; the account's pose is gone")
    }

    func testSignedInReaderDoesNotSeeTheGuestCopyAsSaved() async throws {
        let store = makeStore()
        try await store.add(GuestSavedStoreTests.pose("p2"))
        let remote = RecordingRemote()
        remote.communityItems = [community("p1"), community("p2")]
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { true }, guestStore: store
        )

        let page = try await adapter.posesPage(query: nil, filter: .community, offset: 0, limit: 20)

        XCTAssertEqual(page.poses.map(\.isSaved), [false, false], "the guest's copy belongs to no account")
    }

    func testCommunityReadDoesNotWaitForTheMerge() async throws {
        let store = makeStore()
        try await store.add(GuestSavedStoreTests.pose("a"))
        let server = FakeSavedServer()
        server.holdAll = true
        let merger = GuestSavedMerger(
            store: store, put: { try await server.put($0) }, generation: { 1 }, readWait: 30
        )
        let remote = RecordingRemote()
        remote.communityItems = [community("p1")]
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { true }, guestStore: store, merger: merger
        )

        let returned = expectation(description: "community read did not wait out the 30 s")
        Task {
            _ = try? await adapter.posesPage(query: nil, filter: .community, offset: 0, limit: 20)
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 3)
        server.releaseAll()
    }

    func testMergeThatLandsWhileTheListIsStillLoadingReadsAgain() async {
        let service = HeldFirstReadService()
        let model = PosesViewModel(service: service, debounceNanoseconds: 1_000_000)
        model.filter = .saved
        model.cancelPendingSearch()

        let firstRead = expectation(description: "first read is out")
        service.onRead = { count in if count == 1 { firstRead.fulfill() } }
        let load = Task { await model.load() }
        await fulfillment(of: [firstRead], timeout: 3)

        let secondRead = expectation(description: "the merge triggered a second read")
        service.onRead = { count in if count == 2 { secondRead.fulfill() } }
        NotificationCenter.default.post(name: .guestSavedMerged, object: nil)
        await fulfillment(of: [secondRead], timeout: 3)
        service.releaseFirstRead()
        await load.value

        XCTAssertEqual(model.state.rows.map(\.id).sorted(), ["a", "b"], "the read that missed the merged pose is superseded")
    }

    func testPickerSavedChipReloadsWhenTheSessionChangesWithTheSheetOpen() {
        let guest = CameraSavedScopeTaskKey.resolve(scope: .saved, stage: .list, isSignedIn: false)
        let signedIn = CameraSavedScopeTaskKey.resolve(scope: .saved, stage: .list, isSignedIn: true)
        XCTAssertNotEqual(guest, signedIn, "the load task restarts, so a reset chip does not spin forever")
    }

    // MARK: the model's tap

    func testGuestTapOnSaveConfirmsAndSticksInTheModel() async {
        let store = makeStore()
        let service = PoseSessionBookmarkService(isSignedIn: { false }, account: SpyBookmarkService(), guest: store)
        let model = PosesViewModel(service: StaticPoseService(rows: []), bookmarkService: service)
        let pose = GuestSavedStoreTests.pose("a")

        let saved = await model.toggleSaved(for: pose)
        XCTAssertEqual(saved, .saved(true))
        XCTAssertTrue(model.savedState(for: pose))
        let stored = await store.all().map(\.id)
        XCTAssertEqual(stored, ["a"])

        let removed = await model.toggleSaved(for: pose)
        XCTAssertEqual(removed, .saved(false))
        let after = await store.all().map(\.id)
        XCTAssertEqual(after, [])
    }

    // MARK: the guest's Saved read

    func testGuestSavedReadsTheDeviceCopyNotTheServer() async throws {
        let store = makeStore()
        try! await store.add(GuestSavedStoreTests.pose("a"))
        try! await store.add(GuestSavedStoreTests.pose("b"))
        let remote = RecordingRemote()
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { false }, guestStore: store
        )

        let page = try await adapter.posesPage(query: nil, filter: .saved, offset: 0, limit: 20)

        XCTAssertEqual(page.poses.map(\.id), ["b", "a"])
        XCTAssertTrue(page.poses.allSatisfy(\.isSaved))
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(remote.savedCalls, 0, "no /api/me/saved without a session")
        XCTAssertEqual(remote.communityCalls, 0, "and the community feed is not drawn as Saved either")
    }

    func testCameraPickerSavedChipReadsTheSameGuestCopy() async throws {
        let store = makeStore()
        try! await store.add(GuestSavedStoreTests.pose("a"))
        let filterState = PoseFilterState()
        filterState.filter = .saved
        let adapter = PoseAPIServiceAdapter(
            remote: RecordingRemote(), baseURL: "https://api.example.com", filterState: filterState,
            hasSession: { false }, guestStore: store
        )
        let rows = try await adapter.poses(query: nil)
        XCTAssertEqual(rows.map(\.id), ["a"])
    }

    func testCommunityRowsShowGuestSavedPosesAsSaved() async throws {
        let store = makeStore()
        try! await store.add(GuestSavedStoreTests.pose("p2"))
        let remote = RecordingRemote()
        remote.communityItems = [community("p1"), community("p2")]
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { false }, guestStore: store
        )

        let page = try await adapter.posesPage(query: nil, filter: .community, offset: 0, limit: 20)

        XCTAssertEqual(page.poses.map(\.isSaved), [false, true], "p2 was saved by this guest, so its detail offers Remove")
    }

    func testGuestCameraPickerSavedChipShowsTheGuestRows() {
        let rows = [GuestSavedStoreTests.pose("a").saved()]
        let stage = SavedSurfaceStage.resolve(isSessionResolved: true, isSignedIn: false)
        XCTAssertEqual(
            CameraSavedScopePresentation.resolve(stage: stage, state: .loaded(rows), isOffline: false),
            .rows(rows),
            "a guest who saved a pose finds it in the camera picker, not a sign-in wall"
        )
    }

    func testModelAsksTheServiceForSavedEvenWithoutASession() async {
        // The model used to turn a signed-out Saved into the community feed before the service saw it.
        let boundary = SessionBoundary(tokenStorage: EmptyTokenStorage())
        let service = RecordingPoseService()
        let model = PosesViewModel(service: service, boundary: boundary, debounceNanoseconds: 1_000_000)
        model.filter = .saved
        model.cancelPendingSearch()
        await model.load()
        XCTAssertEqual(service.filters.last, .saved)
    }

    func testSavedReadWaitsForMergeAtMostTheWaitThenShowsTheAccountList() async throws {
        let store = makeStore()
        try! await store.add(GuestSavedStoreTests.pose("a"))
        let server = FakeSavedServer(account: ["b"])
        server.holdAll = true
        let merger = GuestSavedMerger(
            store: store, put: { try await server.put($0) }, generation: { 1 }, readWait: 0.05
        )
        let remote = RecordingRemote()
        remote.savedItems = [community("b")]
        let adapter = PoseAPIServiceAdapter(
            remote: remote, baseURL: "https://api.example.com", filterState: PoseFilterState(),
            hasSession: { true }, guestStore: store, merger: merger
        )

        let returned = expectation(description: "saved read returned with the merge still out")
        let result = GuestMergeBox<PosePage?>(nil)
        Task {
            result.value = try? await adapter.posesPage(query: nil, filter: .saved, offset: 0, limit: 20)
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 3)
        XCTAssertEqual(result.value?.poses.map(\.id), ["b"])
        XCTAssertEqual(server.puts, ["a"], "the merge was started by the read")
        server.releaseAll()
    }

    func testModelReadsAgainWhenTheMergeFinishesLater() async {
        let service = MutableSavedService(rows: [GuestSavedStoreTests.pose("b").saved()])
        let model = PosesViewModel(service: service, debounceNanoseconds: 1_000_000)
        model.filter = .saved
        model.cancelPendingSearch()
        await model.load()
        XCTAssertEqual(model.state.rows.map(\.id), ["b"])

        let both = expectation(description: "list shows the merged pose too")
        let cancellable = model.$state.sink { state in
            if state.rows.map(\.id).sorted() == ["a", "b"] { both.fulfill() }
        }
        service.rows = [GuestSavedStoreTests.pose("a").saved(), GuestSavedStoreTests.pose("b").saved()]
        NotificationCenter.default.post(name: .guestSavedMerged, object: nil)
        await fulfillment(of: [both], timeout: 3)
        cancellable.cancel()
    }
}

// MARK: - Doubles

private extension NativePose {
    func saved() -> NativePose {
        var copy = self
        copy.isSaved = true
        return copy
    }
}

private final class HeldFirstReadService: PoseServing, @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0
    private var release: CheckedContinuation<Void, Never>?
    private var released = false
    var onRead: (@Sendable (Int) -> Void)?

    func poses(query: String?) async throws -> [NativePose] { [] }
    func pose(id: String) async throws -> NativePose { GuestSavedStoreTests.pose("x") }

    func posesPage(query: String?, filter: PoseFilter, offset: Int, limit: Int) async throws -> PosePage {
        let count = lock.withLock { () -> Int in reads += 1; return reads }
        onRead?(count)
        if count == 1 {
            // The first read is answered before the merge landed: the account list has only b.
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.withLock {
                    if released { continuation.resume() } else { release = continuation }
                }
            }
            return PosePage(poses: [GuestSavedStoreTests.pose("b")], hasMore: false, consumed: 1)
        }
        return PosePage(poses: [GuestSavedStoreTests.pose("a"), GuestSavedStoreTests.pose("b")], hasMore: false, consumed: 2)
    }

    func releaseFirstRead() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { release = nil }
            return release
        }
        pending?.resume()
    }
}

private final class GuestMergeSignedInStorage: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: SessionCredentials? = SessionCredentials(accessToken: "access", refreshToken: "refresh")
    func saveCredentials(_ credentials: SessionCredentials) { lock.withLock { self.credentials = credentials } }
    func loadCredentials() -> SessionCredentials? { lock.withLock { credentials } }
    func clearCredentials() { lock.withLock { credentials = nil } }
}

private final class SpyBookmarkService: PoseBookmarkServing, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    var calls: [String] { lock.withLock { log } }

    func savePose(poseId: String) async throws { lock.withLock { log.append("save:\(poseId)") } }
    func unsavePose(poseId: String) async throws { lock.withLock { log.append("unsave:\(poseId)") } }
}

private struct EmptyTokenStorage: TokenStoring {
    func saveCredentials(_ credentials: SessionCredentials) {}
    func loadCredentials() -> SessionCredentials? { nil }
    func clearCredentials() {}
}

private struct StaticPoseService: PoseServing {
    let rows: [NativePose]
    func poses(query: String?) async throws -> [NativePose] { rows }
    func pose(id: String) async throws -> NativePose { rows[0] }
}

private final class MutableSavedService: PoseServing, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [NativePose]
    init(rows: [NativePose]) { stored = rows }
    var rows: [NativePose] {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
    func poses(query: String?) async throws -> [NativePose] { rows }
    func pose(id: String) async throws -> NativePose { rows[0] }
}

private final class RecordingPoseService: PoseServing, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [PoseFilter] = []
    var filters: [PoseFilter] { lock.withLock { seen } }

    func poses(query: String?) async throws -> [NativePose] { [] }
    func pose(id: String) async throws -> NativePose { GuestSavedStoreTests.pose("x") }
    func posesPage(query: String?, filter: PoseFilter, offset: Int, limit: Int) async throws -> PosePage {
        lock.withLock { seen.append(filter) }
        return .end
    }
}

private final class RecordingRemote: PoseRemoteFetching, @unchecked Sendable {
    var communityItems: [CommunityPose] = []
    var savedItems: [CommunityPose] = []
    private(set) var communityCalls = 0
    private(set) var savedCalls = 0

    func fetchCommunity(page: Int, limit: Int, query: String?) async throws -> PoseRemotePage {
        communityCalls += 1
        return PoseRemotePage(poses: communityItems, total: communityItems.count)
    }

    func fetchSaved(page: Int, limit: Int) async throws -> PoseRemotePage {
        savedCalls += 1
        return PoseRemotePage(poses: savedItems, total: savedItems.count)
    }
}
