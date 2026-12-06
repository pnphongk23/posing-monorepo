import XCTest
@testable import iosApp

/// What a guest keeps on the device (TC-SAV-017, TC-SAV-025).
final class GuestSavedStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("guest-saved-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var fileURL: URL { directory.appendingPathComponent("guest-saved.json") }

    static func pose(_ id: String, name: String? = nil) -> NativePose {
        NativePose(
            id: id,
            name: name ?? "Pose \(id)",
            category: "Standing",
            imageURL: URL(string: "https://example.com/\(id).jpg"),
            instructions: ["Step one"],
            isSaved: false,
            guideURL: URL(string: "https://example.com/\(id)-skeleton.png")
        )
    }

    func testAWriteThatFailsIsReportedAndLeavesTheListAsItWas() async throws {
        // The folder the file would live in is a regular file, so the write cannot succeed.
        let blocker = directory.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let store = GuestSavedStore(fileURL: blocker.appendingPathComponent("guest-saved.json"))

        do {
            try await store.add(Self.pose("a"))
            XCTFail("a save that never reached the disk must not look saved")
        } catch {}
        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, [], "and it is not shown as saved until relaunch loses it")
    }

    func testAddedPoseIsListedAsSavedWithItsMedia() async {
        let store = GuestSavedStore(fileURL: fileURL)
        try! await store.add(Self.pose("a"))
        let all = await store.all()
        XCTAssertEqual(all.map(\.id), ["a"])
        let native = all.first?.nativePose
        XCTAssertEqual(native?.isSaved, true)
        XCTAssertEqual(native?.imageURL?.absoluteString, "https://example.com/a.jpg")
        XCTAssertEqual(native?.guideURL?.absoluteString, "https://example.com/a-skeleton.png")
        XCTAssertEqual(native?.instructions, ["Step one"])
    }

    func testSavingTheSamePoseTwiceKeepsOneRow() async {
        let store = GuestSavedStore(fileURL: fileURL)
        try! await store.add(Self.pose("a"))
        try! await store.add(Self.pose("a"))
        let ids = await store.all().map(\.id)
        XCTAssertEqual(ids, ["a"])
    }

    func testNewestSaveComesFirstAndRemoveTakesOnlyThatPose() async {
        let store = GuestSavedStore(fileURL: fileURL)
        try! await store.add(Self.pose("a"))
        try! await store.add(Self.pose("b"))
        let order = await store.all().map(\.id)
        XCTAssertEqual(order, ["b", "a"])
        await store.remove(id: "b")
        let rest = await store.all().map(\.id)
        XCTAssertEqual(rest, ["a"])
    }

    func testSavedPosesSurviveARelaunch() async {
        let first = GuestSavedStore(fileURL: fileURL)
        try! await first.add(Self.pose("a"))
        try! await first.add(Self.pose("b"))
        let relaunched = GuestSavedStore(fileURL: fileURL)
        let ids = await relaunched.all().map(\.id)
        XCTAssertEqual(ids, ["b", "a"])
    }

    func testRemovalSurvivesARelaunch() async {
        let first = GuestSavedStore(fileURL: fileURL)
        try! await first.add(Self.pose("a"))
        await first.remove(id: "a")
        let relaunched = GuestSavedStore(fileURL: fileURL)
        let ids = await relaunched.all().map(\.id)
        XCTAssertEqual(ids, [])
    }

    func testCorruptFileReadsAsEmptyAndStaysUsable() async throws {
        try Data("not json {".utf8).write(to: fileURL)
        let store = GuestSavedStore(fileURL: fileURL)
        let before = await store.all()
        XCTAssertEqual(before, [])
        try! await store.add(Self.pose("a"))
        let after = await GuestSavedStore(fileURL: fileURL).all().map(\.id)
        XCTAssertEqual(after, ["a"], "a corrupt file is replaced by the next save, never a crash")
    }

    func testPageFiltersByNameAndWindowsTheRows() async {
        let store = GuestSavedStore(fileURL: fileURL)
        try! await store.add(Self.pose("1", name: "Walk left"))
        try! await store.add(Self.pose("2", name: "Sit"))
        try! await store.add(Self.pose("3", name: "Walk right"))
        let walks = await store.page(query: "walk", offset: 0, limit: 20)
        XCTAssertEqual(walks.poses.map(\.id), ["3", "1"])
        XCTAssertEqual(walks.total, 2)
        let window = await store.page(query: nil, offset: 1, limit: 1)
        XCTAssertEqual(window.poses.map(\.id), ["2"])
        XCTAssertEqual(window.total, 3)
        XCTAssertTrue(window.poses.allSatisfy(\.isSaved))
    }
}
