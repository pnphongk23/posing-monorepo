import Kingfisher
import SwiftUI
import XCTest
@testable import iosApp

/// Opening a community detail online must leave every size the camera and the viewer draw in the image
/// cache, otherwise "I opened it" does not mean "it works offline".
@MainActor
final class PoseOfflinePrefetchTests: XCTestCase {
    private var stored: [(String, String)] = []

    override func tearDown() async throws {
        for (key, identifier) in stored {
            try? await ImageCache.default.removeImage(forKey: key, processorIdentifier: identifier, fromMemory: true, fromDisk: true)
        }
        stored = []
    }

    private func makePose(image: String? = "photo", guide: String? = "line") -> NativePose {
        let token = UUID().uuidString
        return NativePose(
            id: "p-\(token)", name: "Tree", category: "Standing",
            imageURL: image.flatMap { URL(string: "https://offline.test/\(token)/\($0).jpg") },
            instructions: [], isSaved: false,
            guideURL: guide.flatMap { URL(string: "https://offline.test/\(token)/\($0).png") }
        )
    }

    private func seed(_ target: PoseOfflineImageTarget) {
        let identifier = AppImage.downsample(points: target.points, contentMode: target.contentMode).identifier
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        ImageCache.default.store(image, forKey: target.url.cacheKey, processorIdentifier: identifier, toDisk: false)
        stored.append((target.url.cacheKey, identifier))
    }

    func testTargetsAreTheHeroTheOverlayAndTheViewerPhoto() {
        let pose = makePose()

        let targets = PoseOfflinePrefetch.targets(for: pose)

        XCTAssertEqual(targets.count, 3)
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.imageURL!, points: PoseDetailLayoutMetrics.heroArtworkPoints, contentMode: .fill)),
                      "the detail hero")
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.imageURL!, points: FullScreenImageTarget.drawSize, contentMode: .fit)),
                      "the viewer's original photo")
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.guideURL!, points: FullScreenImageTarget.drawSize, contentMode: .fit)),
                      "the camera overlay and the viewer skeleton share one entry")
    }

    func testAPoseWithoutALineDrawingHasNoOverlayTarget() {
        let targets = PoseOfflinePrefetch.targets(for: makePose(guide: nil))
        XCTAssertEqual(targets.count, 2)
    }

    func testAPoseWithoutArtHasNothingToPrefetch() {
        XCTAssertTrue(PoseOfflinePrefetch.targets(for: makePose(image: nil, guide: nil)).isEmpty)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(makePose(image: nil, guide: nil)), "nothing to wait for is ready, not stuck")
    }

    func testReadyOnlyOnceEverySizeIsCached() {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        XCTAssertFalse(PoseOfflinePrefetch.isReady(pose))

        for target in targets.dropLast() { seed(target) }
        XCTAssertFalse(PoseOfflinePrefetch.isReady(pose), "the grid thumbnail alone, or two of three sizes, is not offline-ready")

        seed(targets.last!)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose))
    }

    func testPrefetchLoadsEveryMissingTargetOnceAndLeavesThePoseReady() async {
        let pose = makePose()
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { target in
            loaded.append(target)
            self.seed(target)
        }

        XCTAssertEqual(Set(loaded.map(\.url)), Set([pose.imageURL!, pose.guideURL!]))
        XCTAssertEqual(loaded.count, 3)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose))
    }

    func testPrefetchSkipsWhatIsAlreadyCached() async {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        targets.forEach(seed)
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { loaded.append($0) }

        XCTAssertTrue(loaded.isEmpty, "a second open must not download anything")
    }

    func testPrefetchOnlyLoadsTheTargetsStillMissing() async {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        seed(targets[0])
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { loaded.append($0) }

        XCTAssertEqual(loaded.count, targets.count - 1)
        XCTAssertFalse(loaded.contains(targets[0]))
    }
}
