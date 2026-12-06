import XCTest
import Combine
@testable import iosApp

private let credentialsA = SessionCredentials(accessToken: "access-a", refreshToken: "refresh-a")
private let credentialsB = SessionCredentials(accessToken: "access-b", refreshToken: "refresh-b")

private final class SavedIDsTokenStorage: TokenStoring, @unchecked Sendable {
    private var credentials: SessionCredentials?
    init(credentials: SessionCredentials?) { self.credentials = credentials }
    func saveCredentials(_ credentials: SessionCredentials) { self.credentials = credentials }
    func loadCredentials() -> SessionCredentials? { credentials }
    func clearCredentials() { credentials = nil }
}

/// The community feed as the server sends it: no row carries a saved flag.
private func explorePose(_ id: String = "explore-1") -> NativePose {
    NativePose(id: id, name: "Explore \(id)", category: "Standing", imageURL: nil, instructions: [], isSaved: false)
}

private struct CommunityFeed: PoseServing {
    let rows: [NativePose]
    func poses(query: String?) async throws -> [NativePose] { rows }
    func pose(id: String) async throws -> NativePose { rows[0] }
}

private final class SavedIDsStub: PoseSavedIDsServing, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: Set<String>
    private var failure: Error?
    private var calls = 0

    init(ids: Set<String> = [], failure: Error? = nil) {
        self.ids = ids
        self.failure = failure
    }

    var callCount: Int { lock.withLock { calls } }
    func set(ids: Set<String>) { lock.withLock { self.ids = ids; failure = nil } }
    func set(failure: Error) { lock.withLock { self.failure = failure } }

    func savedPoseIDs() async throws -> Set<String> {
        try lock.withLock {
            calls += 1
            if let failure { throw failure }
            return ids
        }
    }
}

/// Holds the read until the test lets it answer, so a Save / Unsave can land while it is in flight.
private final class GatedSavedIDs: PoseSavedIDsServing, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Set<String>, Never>?
    private var started = false
    var hasStarted: Bool { lock.withLock { started } }

    func savedPoseIDs() async throws -> Set<String> {
        await withCheckedContinuation { (pending: CheckedContinuation<Set<String>, Never>) in
            lock.withLock { started = true; continuation = pending }
        }
    }

    func answer(_ ids: Set<String>) {
        let pending = lock.withLock { () -> CheckedContinuation<Set<String>, Never>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(returning: ids)
    }
}

private final class AcceptingBookmarks: PoseBookmarkServing, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [String] = []
    private var unsaved: [String] = []
    var savedCalls: [String] { lock.withLock { saved } }
    var unsavedCalls: [String] { lock.withLock { unsaved } }
    func savePose(poseId: String) async throws { lock.withLock { saved.append(poseId) } }
    func unsavePose(poseId: String) async throws { lock.withLock { unsaved.append(poseId) } }
}

/// A detail opened from Explore must show the account's real saved state. The community routes never
/// carry a saved flag, so the model overlays the account's saved ids on its saved state — and only
/// there: Explore rows keep no badge.
@MainActor
final class PoseDetailSavedStateTests: XCTestCase {
    private func makeModel(
        rows: [NativePose] = [explorePose()],
        ids: SavedIDsStub,
        bookmarks: AcceptingBookmarks? = nil,
        boundary: SessionBoundary? = nil
    ) -> PosesViewModel {
        let model = PosesViewModel(
            service: CommunityFeed(rows: rows),
            bookmarkService: bookmarks,
            boundary: boundary,
            savedIDsService: ids
        )
        model.filter = .community
        return model
    }

    private func waitUntil(_ what: String, timeout: TimeInterval = 5, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return XCTFail("timed out waiting for \(what)") }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    // a. A signed-in account that already saved the pose sees "Remove from saved" from Explore.
    func testExploreDetailOfAnAlreadySavedPoseReadsSaved() async {
        let ids = SavedIDsStub(ids: ["explore-1"])
        let model = makeModel(ids: ids)
        await model.load()
        await model.loadAccountSavedIDs()

        XCTAssertTrue(model.savedState(for: explorePose()), "the account saved it, so the detail offers Remove")
        XCTAssertFalse(model.savedState(for: explorePose("other")), "a pose the account did not save stays Save")
        guard case .loaded(let rows) = model.state else { return XCTFail("expected the feed, got \(model.state)") }
        XCTAssertTrue(rows.allSatisfy { !$0.isSaved }, "the Explore list keeps no saved badge")
    }

    // b. A guest save that the sign-in merge moved onto the account shows as saved once the merge lands.
    func testMergedGuestSaveReadsSavedAfterTheMergeLands() async {
        let ids = SavedIDsStub(ids: [])
        let model = makeModel(ids: ids)
        await model.load()
        await model.loadAccountSavedIDs()
        XCTAssertFalse(model.savedState(for: explorePose()))

        ids.set(ids: ["explore-1"])
        NotificationCenter.default.post(name: .guestSavedMerged, object: nil)

        await waitUntil("the merged save to read as saved") { model.savedState(for: explorePose()) }
    }

    // c. An unsave (from the detail or from Saved) is what the next Explore open shows; a re-save too.
    func testUnsaveThenReopenFromExploreReadsSaveAndSavingAgainReadsRemove() async {
        let ids = SavedIDsStub(ids: ["explore-1"])
        let bookmarks = AcceptingBookmarks()
        let model = makeModel(ids: ids, bookmarks: bookmarks)
        await model.load()
        await model.loadAccountSavedIDs()
        XCTAssertTrue(model.savedState(for: explorePose()))

        let removed = await model.toggleSaved(for: explorePose())
        XCTAssertEqual(removed, .saved(false))
        XCTAssertEqual(bookmarks.unsavedCalls, ["explore-1"], "the toggle on a saved pose is an unsave")
        XCTAssertFalse(model.savedState(for: explorePose()), "reopened from Explore it offers Save again")

        let saved = await model.toggleSaved(for: explorePose())
        XCTAssertEqual(saved, .saved(true))
        XCTAssertTrue(model.savedState(for: explorePose()))
        XCTAssertEqual(ids.callCount, 1, "toggling updates the local copy instead of re-reading the account")
    }

    // c'. The same when the unsave happened on another screen (Saved) and only reached the model as a confirmed state.
    func testUnsaveConfirmedElsewhereWinsOverTheLoadedIds() async {
        let ids = SavedIDsStub(ids: ["explore-1"])
        let model = makeModel(ids: ids)
        await model.load()
        await model.loadAccountSavedIDs()

        model.updateSavedLocally(poseID: "explore-1", saved: false)

        XCTAssertFalse(model.savedState(for: explorePose()))
    }

    // d. Sign-out and an account switch never leave the previous account's saved ids behind.
    func testSignOutAndAccountSwitchDropThePreviousAccountsSavedIDs() async {
        let boundary = SessionBoundary(tokenStorage: SavedIDsTokenStorage(credentials: credentialsA))
        let ids = SavedIDsStub(ids: ["explore-1"])
        let model = makeModel(ids: ids, boundary: boundary)
        await model.load()
        await model.loadAccountSavedIDs()
        XCTAssertTrue(model.savedState(for: explorePose()))

        ids.set(ids: [])
        await boundary.signOut()
        await waitUntil("the sign-out reset") { model.accountSavedIDs == nil || model.accountSavedIDs?.isEmpty == true }
        XCTAssertFalse(model.savedState(for: explorePose()), "after sign-out A's saved pose is not shown as saved")

        await boundary.saveCredentials(credentialsB)
        await model.loadAccountSavedIDs()
        XCTAssertFalse(model.savedState(for: explorePose()), "B has not saved it, whatever A had")
    }

    // e. The account route failing (offline, 5xx) never blocks the detail and falls back to the row's own state.
    func testFailingSavedIDsReadDoesNotBlockTheDetail() async {
        let ids = SavedIDsStub(failure: URLError(.notConnectedToInternet))
        let model = makeModel(ids: ids)
        await model.load()
        await model.loadAccountSavedIDs()

        XCTAssertNil(model.accountSavedIDs, "a failed read is unknown, not empty")
        XCTAssertFalse(model.savedState(for: explorePose()))
        XCTAssertTrue(model.savedState(for: NativePose(
            id: "x", name: "x", category: "", imageURL: nil, instructions: [], isSaved: true
        )), "a row that says saved still reads saved")
        guard case .loaded = model.state else { return XCTFail("the list must still load, got \(model.state)") }
    }

    // e'. After a failure the next refresh reads again and recovers.
    func testForcedRefreshRecoversAfterAFailedRead() async {
        let ids = SavedIDsStub(failure: URLError(.timedOut))
        let model = makeModel(ids: ids)
        await model.loadAccountSavedIDs()
        XCTAssertNil(model.accountSavedIDs)

        ids.set(ids: ["explore-1"])
        await model.loadAccountSavedIDs(force: true)

        XCTAssertTrue(model.savedState(for: explorePose()))
    }

    // f. Opening details never re-reads the account: one read per session, an explicit force re-reads.
    func testTheAccountIsReadOncePerSessionNotPerDetail() async {
        let ids = SavedIDsStub(ids: ["explore-1"])
        let model = makeModel(ids: ids)
        await model.load()

        await model.loadAccountSavedIDs()
        for _ in 0..<5 {
            _ = model.savedState(for: explorePose())
            await model.loadAccountSavedIDs()
        }
        XCTAssertEqual(ids.callCount, 1, "five detail opens, one account read")

        await model.loadAccountSavedIDs(force: true)
        XCTAssertEqual(ids.callCount, 2, "an explicit refresh reads again")
    }

    // A Save / Unsave while the ids are unknown must not invent a set that says "everything else is unsaved".
    func testSavingWhileTheIDsAreUnknownLeavesThemUnknown() async {
        let ids = SavedIDsStub(failure: URLError(.notConnectedToInternet))
        let bookmarks = AcceptingBookmarks()
        let model = makeModel(ids: ids, bookmarks: bookmarks)
        await model.load()
        await model.loadAccountSavedIDs()
        XCTAssertNil(model.accountSavedIDs)

        let outcome = await model.toggleSaved(for: explorePose("explore-1"))

        XCTAssertEqual(outcome, .saved(true))
        XCTAssertNil(model.accountSavedIDs, "one confirmed save does not make the account's saved set known")
        XCTAssertTrue(model.savedState(for: explorePose("explore-1")), "the confirmed save itself still shows")

        ids.set(ids: ["explore-1", "explore-2"])
        await model.loadAccountSavedIDs(force: true)
        XCTAssertTrue(model.savedState(for: explorePose("explore-2")), "the next read still finds the other saved pose")
    }

    // A read that was in flight when the user saved or unsaved answers with the older truth; the confirmed state wins.
    func testLateReadDoesNotOverrideASaveConfirmedWhileItWasInFlight() async {
        let gated = GatedSavedIDs()
        let bookmarks = AcceptingBookmarks()
        let model = PosesViewModel(
            service: CommunityFeed(rows: [explorePose()]),
            bookmarkService: bookmarks,
            savedIDsService: gated
        )
        model.filter = .community
        await model.load()

        let read = Task { await model.loadAccountSavedIDs() }
        await waitUntil("the read to start") { gated.hasStarted }
        let outcome = await model.toggleSaved(for: explorePose())
        XCTAssertEqual(outcome, .saved(true))
        gated.answer([])
        await read.value

        XCTAssertTrue(model.savedState(for: explorePose()), "the read predates the save, the save wins")
    }

    func testLateReadDoesNotOverrideAnUnsaveConfirmedWhileItWasInFlight() async {
        let gated = GatedSavedIDs()
        let model = PosesViewModel(
            service: CommunityFeed(rows: [explorePose()]),
            bookmarkService: AcceptingBookmarks(),
            savedIDsService: gated
        )
        model.filter = .community
        await model.load()

        let read = Task { await model.loadAccountSavedIDs() }
        await waitUntil("the read to start") { gated.hasStarted }
        model.updateSavedLocally(poseID: "explore-1", saved: false)
        gated.answer(["explore-1"])
        await read.value

        XCTAssertFalse(model.savedState(for: explorePose()), "the read predates the unsave, the unsave wins")
    }
}

/// Reads that answer from the offline Saved catalog.
private final class CacheThenRemoteSavedIDs: PoseSavedIDsServing, @unchecked Sendable {
    private let lock = NSLock()
    private var cached: Set<String>?
    private var remote: Set<String> = []
    private var calls = 0

    init(cached: Set<String>?) { self.cached = cached }

    var callCount: Int { lock.withLock { calls } }
    func goOnline(ids: Set<String>) { lock.withLock { cached = nil; remote = ids } }

    func savedPoseIDs() async throws -> Set<String> { try await savedPoseIDsRead().ids }

    func savedPoseIDsRead() async throws -> PoseSavedIDsRead {
        try lock.withLock {
            calls += 1
            if let cached { return PoseSavedIDsRead(ids: cached, isFromCache: true) }
            return PoseSavedIDsRead(ids: remote, isFromCache: false)
        }
    }
}

@MainActor
final class PoseDetailSavedStateCacheSourceTests: XCTestCase {
    private func makeModel(_ ids: CacheThenRemoteSavedIDs) -> PosesViewModel {
        let model = PosesViewModel(service: CommunityFeed(rows: [explorePose()]), savedIDsService: ids)
        model.filter = .community
        return model
    }

    // A partial offline catalog: a member reads saved, nothing is claimed about the others.
    func testSetFromTheOfflineCatalogOnlyAnswersSavedForItsMembers() async {
        let model = makeModel(CacheThenRemoteSavedIDs(cached: ["explore-1"]))
        await model.loadAccountSavedIDs()

        XCTAssertTrue(model.savedState(for: explorePose("explore-1")))
        XCTAssertFalse(model.savedState(for: explorePose("explore-2")), "absent is not confirmed unsaved: it falls to the row")
        XCTAssertTrue(model.savedState(for: NativePose(
            id: "explore-3", name: "x", category: "", imageURL: nil, instructions: [], isSaved: true
        )), "a row that says saved still reads saved")
    }

    // Back online, the next detail asks the server again (no force) and the server's set replaces the cache's.
    func testIdsTakenFromTheCacheAreReadAgainOnceTheServerAnswers() async {
        let ids = CacheThenRemoteSavedIDs(cached: ["explore-1"])
        let model = makeModel(ids)
        await model.loadAccountSavedIDs()
        XCTAssertEqual(ids.callCount, 1)

        ids.goOnline(ids: ["explore-2"])
        await model.loadAccountSavedIDs()

        XCTAssertEqual(ids.callCount, 2, "a cache-sourced set never counts as the session's read")
        XCTAssertEqual(model.accountSavedIDs, ["explore-2"], "the server's answer replaces the cached ids")

        await model.loadAccountSavedIDs()
        XCTAssertEqual(ids.callCount, 2, "once the server answered, the read is done for the session")
    }
}

/// A service the way the live composition hands it over: it reads the feed and also answers the
/// account's saved ids, but nobody passes the ids service separately.
private struct FeedAndSavedIDs: PoseServing, PoseSavedIDsServing {
    let rows: [NativePose]
    let ids: Set<String>
    func poses(query: String?) async throws -> [NativePose] { rows }
    func pose(id: String) async throws -> NativePose { rows[0] }
    func savedPoseIDs() async throws -> Set<String> { ids }
}

/// `AppFeatureRoot` builds `PosesViewModel(service:bookmarkService:boundary:)` for Explore, Create and
/// Library, never with a saved-ids service, so a model has to find the ids on the service it was handed.
@MainActor
final class PoseSavedIDsCompositionTests: XCTestCase {
    func testModelBuiltLikeAppFeatureRootReadsTheAccountSavedIDsFromItsService() async {
        let model = PosesViewModel(
            service: FeedAndSavedIDs(rows: [explorePose("pose-x")], ids: ["pose-x"]),
            bookmarkService: nil,
            boundary: nil
        )

        await model.loadAccountSavedIDs()

        XCTAssertEqual(model.accountSavedIDs, ["pose-x"], "the ids come from the service the model was given")
        XCTAssertTrue(model.savedState(for: explorePose("pose-x")), "a saved pose opened from Explore shows Remove from saved")
        XCTAssertFalse(model.savedState(for: explorePose("pose-y")), "a pose the account did not save stays unsaved")
    }

    func testServiceWithoutASavedIDsAnswerLeavesTheStateUnknown() async {
        let model = PosesViewModel(
            service: CommunityFeed(rows: [explorePose("pose-x")]),
            bookmarkService: nil,
            boundary: nil
        )

        await model.loadAccountSavedIDs()

        XCTAssertNil(model.accountSavedIDs, "no ids answer means unknown, never an empty set")
        XCTAssertFalse(model.savedState(for: explorePose("pose-x")))
    }
}
