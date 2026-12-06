import UIKit
import XCTest
@testable import iosApp

private final class ArtClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)

    func now() -> Date { lock.withLock { current } }
    func advance() { lock.withLock { current = current.addingTimeInterval(60) } }
}

final class PoseCreatedArtStoreTests: XCTestCase {
    private var base: URL!
    private let clock = ArtClock()

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("art-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    private func makeStore(maxBytes: Int = 50_000_000, maxPoses: Int = 30, account: String = "account-a") -> CreatedPoseArtStore {
        CreatedPoseArtStore(
            rootDirectory: CreatedPoseArtStore.rootDirectory(accountId: account, base: base),
            maxBytes: maxBytes,
            maxPoses: maxPoses,
            now: { [clock] in clock.now() }
        )
    }

    private func bytes(_ count: Int) -> Data { Data(repeating: 7, count: count) }

    func testWrittenArtReadsBackPerKindAndPose() throws {
        let store = makeStore()
        try store.write(bytes(10), kind: .hero, poseId: "p1")
        try store.write(bytes(20), kind: .overlay, poseId: "p1")

        XCTAssertEqual(store.read(kind: .hero, poseId: "p1")?.count, 10)
        XCTAssertEqual(store.read(kind: .overlay, poseId: "p1")?.count, 20)
        XCTAssertNil(store.read(kind: .hero, poseId: "p2"))
        XCTAssertEqual(store.totalBytes, 30)
        XCTAssertEqual(store.poseCount, 1)
    }

    func testTheCopyIsExcludedFromBackup() throws {
        let store = makeStore()
        try store.write(bytes(10), kind: .hero, poseId: "p1")

        let root = CreatedPoseArtStore.rootDirectory(accountId: "account-a", base: base)
        let values = try root.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true, "created art is re-creatable from the server, so it must not fill the user's iCloud backup")
    }

    func testAWriteThatBeganBeforeAWipeLeavesNothingBehind() throws {
        let store = makeStore()
        let began = store.generation

        store.removeAll()
        try store.write(bytes(10), kind: .hero, poseId: "p1", generation: began)

        XCTAssertEqual(store.poseCount, 0, "a copy of the previous Account's pose must not land after the session changed")
        XCTAssertNil(store.read(kind: .hero, poseId: "p1"))
    }

    func testAWriteThatBeganAfterTheWipeIsKept() throws {
        let store = makeStore()
        store.removeAll()

        try store.write(bytes(10), kind: .hero, poseId: "p1", generation: store.generation)

        XCTAssertNotNil(store.read(kind: .hero, poseId: "p1"))
    }

    func testTheGenerationOnlyMovesOnAWipe() throws {
        let store = makeStore()
        let first = store.generation
        try store.write(bytes(10), kind: .hero, poseId: "p1")
        XCTAssertEqual(store.generation, first)

        store.removeAll()
        XCTAssertEqual(store.generation, first + 1)
    }

    func testTheSessionChangeWipeAlsoDropsAWriteStillInFlightInTheAppStore() throws {
        let began = CreatedPoseOffline.store.generation

        CreatedPoseOffline.removeEverything()

        XCTAssertNotEqual(CreatedPoseOffline.store.generation, began, "the app's own store must see the wipe the coordinator runs")
    }

    func testTheAccountIdIsNotWrittenToThePath() {
        let root = CreatedPoseArtStore.rootDirectory(accountId: "someone@example.com", base: base)
        XCTAssertFalse(root.path.contains("someone"), "an email address must not become a folder name")
    }

    func testRemoveAllForSessionChangeWipesEveryAccountFolder() throws {
        try makeStore(account: "account-a").write(bytes(10), kind: .hero, poseId: "p1")
        try makeStore(account: "account-b").write(bytes(10), kind: .hero, poseId: "p2")

        CreatedPoseArtStore.removeAllAccounts(base: base)

        XCTAssertEqual(makeStore(account: "account-a").poseCount, 0)
        XCTAssertEqual(makeStore(account: "account-b").poseCount, 0)
    }

    func testRemoveAllClearsTheStore() throws {
        let store = makeStore()
        try store.write(bytes(10), kind: .hero, poseId: "p1")

        store.removeAll()

        XCTAssertEqual(store.totalBytes, 0)
        XCTAssertNil(store.read(kind: .hero, poseId: "p1"))
    }

    func testCountCeilingEvictsTheLeastRecentlyViewedPose() throws {
        let store = makeStore(maxPoses: 2)
        for id in ["p1", "p2"] {
            try store.write(bytes(10), kind: .hero, poseId: id)
            clock.advance()
        }
        _ = store.read(kind: .hero, poseId: "p1")
        clock.advance()

        try store.write(bytes(10), kind: .hero, poseId: "p3")

        XCTAssertEqual(store.poseCount, 2)
        XCTAssertNotNil(store.read(kind: .hero, poseId: "p1"), "viewing p1 made p2 the oldest")
        XCTAssertNil(store.read(kind: .hero, poseId: "p2"))
        XCTAssertNotNil(store.read(kind: .hero, poseId: "p3"), "the pose just written is never the one evicted")
    }

    func testByteCeilingEvictsOldestFirstUntilItFits() throws {
        let store = makeStore(maxBytes: 100)
        for id in ["p1", "p2", "p3"] {
            try store.write(bytes(40), kind: .hero, poseId: id)
            clock.advance()
        }

        XCTAssertLessThanOrEqual(store.totalBytes, 100)
        XCTAssertNil(store.read(kind: .hero, poseId: "p1"))
        XCTAssertNotNil(store.read(kind: .hero, poseId: "p2"))
        XCTAssertNotNil(store.read(kind: .hero, poseId: "p3"))
    }

    func testOnePoseLargerThanTheCeilingStillKeepsItself() throws {
        let store = makeStore(maxBytes: 50)

        try store.write(bytes(80), kind: .hero, poseId: "p1")

        XCTAssertNotNil(store.read(kind: .hero, poseId: "p1"), "the pose the user is looking at must not vanish under their eyes")
    }

    func testDefaultCeilingIsFiftyMegabytesOrThirtyPoses() {
        let store = CreatedPoseArtStore(rootDirectory: base.appendingPathComponent("defaults"))
        XCTAssertEqual(store.maxBytes, 50_000_000)
        XCTAssertEqual(store.maxPoses, 30)
    }

    // MARK: - Downsampling

    private func jpeg(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.jpegData(withCompressionQuality: 0.95) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.white.setFill()
            context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        }
    }

    func testDownsampledCopyKeepsTheAspectAndFitsTheLongEdge() throws {
        let original = jpeg(width: 2688, height: 3584)

        let small = try XCTUnwrap(CreatedPoseArtStore.downsampledJPEG(from: original, maxLongEdge: 1200))

        let image = try XCTUnwrap(UIImage(data: small))
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        XCTAssertLessThanOrEqual(max(pixels.width, pixels.height), 1200)
        XCTAssertEqual(pixels.width / pixels.height, 2688.0 / 3584.0, accuracy: 0.01)
        XCTAssertLessThan(small.count, original.count / 4, "the stored copy is a fraction of the downloaded photo")
    }

    func testDownsamplingNeverUpscalesASmallImage() throws {
        let original = jpeg(width: 300, height: 400)

        let copy = try XCTUnwrap(CreatedPoseArtStore.downsampledJPEG(from: original, maxLongEdge: 1200))

        let image = try XCTUnwrap(UIImage(data: copy))
        XCTAssertEqual(max(image.size.width, image.size.height) * image.scale, 400, accuracy: 1)
    }

    func testDownsamplingGarbageReturnsNilInsteadOfStoringIt() {
        XCTAssertNil(CreatedPoseArtStore.downsampledJPEG(from: Data([1, 2, 3]), maxLongEdge: 1200))
    }
}
