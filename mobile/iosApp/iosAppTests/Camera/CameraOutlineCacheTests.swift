import Kingfisher
import SwiftUI
import XCTest
@testable import iosApp

/// `cachedOutlineExists` answers "will the camera draw this guide offline?". The camera stores the
/// outline under its downsample processor, so a probe without that key says "missing" for an outline
/// that is on disk and drops a pose the user can still use.
@MainActor
final class CameraOutlineCacheTests: XCTestCase {
    private var stored: [(String, String)] = []

    override func tearDown() async throws {
        for (key, identifier) in stored {
            try? await ImageCache.default.removeImage(forKey: key, processorIdentifier: identifier, fromMemory: true, fromDisk: true)
        }
        stored = []
    }

    private func store(_ url: URL, processorIdentifier: String) {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        ImageCache.default.store(image, forKey: url.cacheKey, processorIdentifier: processorIdentifier, toDisk: false)
        stored.append((url.cacheKey, processorIdentifier))
    }

    private func freshURL() -> URL { URL(string: "https://offline.test/\(UUID().uuidString)/skeleton.png")! }

    func testAnOutlineCachedUnderTheCameraProcessorIsFound() {
        let url = freshURL()
        let processor = AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit)
        store(url, processorIdentifier: processor.identifier)

        XCTAssertTrue(CatalogueCameraLastPoseResolver.cachedOutlineExists(url))
    }

    func testAnOutlineNeverLoadedIsNotFound() {
        XCTAssertFalse(CatalogueCameraLastPoseResolver.cachedOutlineExists(freshURL()))
    }

    /// A grid thumbnail of the same file is not the overlay: it is a different, smaller entry.
    func testAThumbnailEntryOfTheSameFileIsNotTheOverlay() {
        let url = freshURL()
        let thumbnail = AppImage.downsample(squarePoints: 56)
        store(url, processorIdentifier: thumbnail.identifier)

        XCTAssertFalse(CatalogueCameraLastPoseResolver.cachedOutlineExists(url))
    }

    func testALocalOutlineFileIsFoundOnlyWhileItExists() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("outline-\(UUID().uuidString).png")
        XCTAssertFalse(CatalogueCameraLastPoseResolver.cachedOutlineExists(file))
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(CatalogueCameraLastPoseResolver.cachedOutlineExists(file))
    }
}
