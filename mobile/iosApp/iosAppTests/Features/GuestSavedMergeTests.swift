import XCTest
@testable import iosApp

/// The sign-in merge: guest poses go onto the account, a pose leaves the device only after the server
/// confirmed it (TC-SAV-019 … TC-SAV-022, TC-SAV-028, TC-SAV-029).
final class GuestSavedMergeTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("guest-merge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore(_ ids: [String]) async -> GuestSavedStore {
        let store = GuestSavedStore(fileURL: directory.appendingPathComponent("guest-saved.json"))
        // Oldest first, so the merge order is the order the ids were given in.
        for id in ids { await store.add(GuestSavedStoreTests.pose(id)) }
        return store
    }

    private func makeMerger(
        _ store: GuestSavedStore,
        server: FakeSavedServer,
        generation: @escaping @Sendable () async -> Int = { 1 },
        readWait: TimeInterval = 0.05,
        onMerged: @escaping @Sendable (GuestMergeSummary) -> Void = { _ in }
    ) -> GuestSavedMerger {
        GuestSavedMerger(
            store: store,
            put: { try await server.put($0) },
            generation: generation,
            readWait: readWait,
            onMerged: onMerged
        )
    }

    private func ids(_ store: GuestSavedStore) async -> [String] {
        await store.all().map(\.id).sorted()
    }

    // MARK: merge

    func testSuccessfulMergeEmptiesTheDeviceAndFillsTheAccount() async {
        let store = await makeStore(["a", "b", "c"])
        let server = FakeSavedServer()
        let summary = await makeMerger(store, server: server).run()

        let local = await ids(store)
        XCTAssertEqual(local, [], "every pose was confirmed, so the guest copy is gone")
        XCTAssertEqual(server.account, ["a", "b", "c"])
        XCTAssertEqual(summary, GuestMergeSummary(merged: 3, dropped: 0, remaining: 0))
    }

    func testPoseAlreadyOnTheAccountIsNotDuplicated() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer(account: ["b", "c"])
        _ = await makeMerger(store, server: server).run()

        XCTAssertEqual(server.account, ["a", "b", "c"], "b exists once: a union, not a sum")
        XCTAssertEqual(server.accountListCount, 3)
        let local = await ids(store)
        XCTAssertEqual(local, [])
    }

    func testMergeOnlyPutsAndNeverDeletesOnTheServer() async {
        let store = await makeStore(["a"])
        let server = FakeSavedServer(account: ["b"])
        _ = await makeMerger(store, server: server).run()
        XCTAssertEqual(server.puts, ["a"])
        XCTAssertEqual(server.deleteCount, 0)
        XCTAssertEqual(server.account, ["a", "b"], "the account's own poses are untouched")
    }

    func testNetworkErrorMidwayKeepsTheRestAndTheNextRunFinishes() async {
        let store = await makeStore(["a", "b", "c"])
        let server = FakeSavedServer()
        server.script["b"] = .failure(URLError(.notConnectedToInternet))
        let merger = makeMerger(store, server: server)

        let first = await merger.run()
        let afterFirst = await ids(store)
        XCTAssertEqual(afterFirst, ["b", "c"], "a is confirmed and gone; b failed and c was never sent")
        XCTAssertEqual(server.account, ["a"])
        XCTAssertEqual(first, GuestMergeSummary(merged: 1, dropped: 0, remaining: 2))

        server.script["b"] = nil
        let second = await merger.run()
        let afterSecond = await ids(store)
        XCTAssertEqual(afterSecond, [])
        XCTAssertEqual(server.account, ["a", "b", "c"])
        XCTAssertEqual(second.merged, 2)
    }

    func testServerErrorKeepsThePoseForARetry() async {
        let store = await makeStore(["a"])
        let server = FakeSavedServer()
        server.script["a"] = .failure(PoseAPIError(code: "503", message: "unavailable"))
        let summary = await makeMerger(store, server: server).run()
        let local = await ids(store)
        XCTAssertEqual(local, ["a"])
        XCTAssertEqual(summary.remaining, 1)
    }

    func testUnauthorizedStopsAndKeepsEverythingLeft() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        server.script["a"] = .failure(PoseAPIError(code: "UNAUTHORIZED", message: "expired"))
        _ = await makeMerger(store, server: server).run()
        let local = await ids(store)
        XCTAssertEqual(local, ["a", "b"])
        XCTAssertEqual(server.puts, ["a"], "a lost session must not keep sending")
    }

    func testSavedRouteNotFoundDropsThatPoseAndMergesTheRest() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        server.script["a"] = .failure(PoseAPIError(code: "NOT_FOUND", message: "Pose not found"))
        let summary = await makeMerger(store, server: server).run()
        let local = await ids(store)
        XCTAssertEqual(local, [], "a is no longer published, so the account could never list it")
        XCTAssertEqual(server.account, ["b"])
        XCTAssertEqual(summary, GuestMergeSummary(merged: 1, dropped: 1, remaining: 0))
    }

    func testForeignNotFoundIsTransientAndKeepsThePose() async {
        // No error envelope (a proxy page, an unknown route): the client reports the bare status.
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        server.script["a"] = .failure(PoseAPIError(code: "404", message: "Server error: 404"))
        let summary = await makeMerger(store, server: server).run()
        let local = await ids(store)
        XCTAssertEqual(local, ["a", "b"])
        XCTAssertEqual(summary, GuestMergeSummary(merged: 0, dropped: 0, remaining: 2))
    }

    func testSessionChangeStopsBeforeTheNextPut() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        let generation = GuestMergeCounter(start: 1)
        server.afterPut = { generation.bump() }
        _ = await makeMerger(store, server: server, generation: { generation.value }).run()
        XCTAssertEqual(server.puts, ["a"], "the session changed, so b is not sent with whoever is signed in now")
        let local = await ids(store)
        XCTAssertEqual(local, ["b"])
    }

    func testConcurrentRunsShareOneMerge() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        server.holdAll = true
        let merger = makeMerger(store, server: server)
        async let first = merger.run()
        async let second = merger.run()
        await server.waitUntilHeld(count: 1)
        server.releaseAll()
        _ = await (first, second)
        XCTAssertEqual(server.puts.sorted(), ["a", "b"], "each pose is sent once, not once per caller")
    }

    // MARK: the read does not hang on the merge

    func testEmptyGuestCopyWaitsForNothing() async {
        let store = await makeStore([])
        let server = FakeSavedServer()
        server.holdAll = true
        let merger = makeMerger(store, server: server, readWait: 30)
        let returned = expectation(description: "read did not wait out the 30 s")
        Task {
            await merger.settleBeforeRead()
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 3)
        XCTAssertEqual(server.puts, [])
    }

    func testSlowMergeDoesNotHoldTheReadPastTheWait() async {
        let store = await makeStore(["a"])
        let server = FakeSavedServer()
        server.holdAll = true
        let merged = expectation(description: "merge finished later")
        let merger = makeMerger(store, server: server, readWait: 0.05, onMerged: { summary in
            if summary.merged == 1 { merged.fulfill() }
        })

        let returned = expectation(description: "read returned while the merge is still out")
        Task {
            await merger.settleBeforeRead()
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 3)
        XCTAssertEqual(server.puts, ["a"], "the merge had started")
        let stillThere = await ids(store)
        XCTAssertEqual(stillThere, ["a"], "and had not finished when the read went ahead")

        server.releaseAll()
        await fulfillment(of: [merged], timeout: 3)
        let after = await ids(store)
        XCTAssertEqual(after, [])
        XCTAssertEqual(server.account, ["a"])
    }

    func testFirstNetworkErrorLetsTheReadGoAtOnce() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        server.script["a"] = .failure(URLError(.timedOut))
        let merger = makeMerger(store, server: server, readWait: 30)
        let returned = expectation(description: "read did not wait out the 30 s")
        Task {
            await merger.settleBeforeRead()
            returned.fulfill()
        }
        await fulfillment(of: [returned], timeout: 3)
        XCTAssertEqual(server.puts, ["a"])
    }

    func testMergeThatMovedPosesSaysSo() async {
        let store = await makeStore(["a", "b"])
        let server = FakeSavedServer()
        let said = expectation(description: "onMerged")
        let seen = GuestMergeBox<GuestMergeSummary?>(nil)
        let merger = makeMerger(store, server: server, onMerged: { summary in
            seen.value = summary
            said.fulfill()
        })
        _ = await merger.run()
        await fulfillment(of: [said], timeout: 3)
        XCTAssertEqual(seen.value?.merged, 2)
    }

    func testMergeThatMovedNothingStaysSilent() async {
        let store = await makeStore([])
        let server = FakeSavedServer()
        let said = expectation(description: "onMerged")
        said.isInverted = true
        let merger = makeMerger(store, server: server, onMerged: { _ in said.fulfill() })
        _ = await merger.run()
        await fulfillment(of: [said], timeout: 0.3)
    }
}

// MARK: - Doubles

/// The saved collection of one account, as the server keeps it: `PUT` adds (idempotent), only a
/// `DELETE` removes. Every call is recorded so a test can assert what was — and was not — sent.
final class FakeSavedServer: @unchecked Sendable {
    private let lock = NSLock()
    private var accountSet: Set<String>
    private var putLog: [String] = []
    private var deletes = 0
    private var pending: [CheckedContinuation<Void, Never>] = []
    private var released = false

    var script: [String: Result<Void, Error>] {
        get { lock.withLock { scriptStorage } }
        set { lock.withLock { scriptStorage = newValue } }
    }
    private var scriptStorage: [String: Result<Void, Error>] = [:]
    var holdAll = false
    var afterPut: (@Sendable () -> Void)?

    init(account: Set<String> = []) { accountSet = account }

    var account: [String] { lock.withLock { accountSet.sorted() } }
    var accountListCount: Int { lock.withLock { accountSet.count } }
    var puts: [String] { lock.withLock { putLog } }
    var deleteCount: Int { lock.withLock { deletes } }

    func put(_ id: String) async throws {
        lock.withLock { putLog.append(id) }
        if holdAll {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.withLock {
                    if released { continuation.resume() } else { pending.append(continuation) }
                }
            }
        }
        if let outcome = lock.withLock({ scriptStorage[id] }) {
            try outcome.get()
        }
        lock.withLock { _ = accountSet.insert(id) }
        afterPut?()
    }

    /// Bounded so a merger that never reaches the server fails the test instead of hanging the run.
    func waitUntilHeld(count: Int, timeout: TimeInterval = 3) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if lock.withLock({ pending.count }) >= count { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func releaseAll() {
        let toResume: [CheckedContinuation<Void, Never>] = lock.withLock {
            released = true
            let held = pending
            pending = []
            return held
        }
        toResume.forEach { $0.resume() }
    }
}

final class GuestMergeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Int
    init(start: Int) { current = start }
    var value: Int { lock.withLock { current } }
    func bump() { lock.withLock { current += 1 } }
}

final class GuestMergeBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
