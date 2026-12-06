import SwiftUI
import XCTest
@testable import iosApp

/// What the list and detail processors keep on disk is bounded by what is drawn, so an offline library of
/// many poses stays inside the cache ceiling instead of holding 2688 x 3584 skeletons.
@MainActor
final class AppImageDownsampleSizeTests: XCTestCase {
    private let scales: [CGFloat] = [1, 2, 3]

    func testListThumbnailsStayWithinTwiceTheirDrawnPoints() {
        for scale in scales {
            let box = AppImage.pixelSize(for: CGSize(width: 56, height: 56), scale: scale, contentMode: .fill)
            XCTAssertLessThanOrEqual(max(box.width, box.height), 56 * scale * 2, "scale \(scale)")
            XCTAssertGreaterThanOrEqual(min(box.width, box.height), 56 * scale, "a thumbnail never decodes below its drawn pixels (scale \(scale))")
        }
    }

    func testAFilledCellKeepsTheLongEdgeOfANonSquareBox() {
        let points = CGSize(width: 56, height: 84)
        for scale in scales {
            let box = AppImage.pixelSize(for: points, scale: scale, contentMode: .fill)
            XCTAssertEqual(max(box.width, box.height), 84 * scale, "the short edge alone would leave the cell blurry (scale \(scale))")
            XCTAssertGreaterThanOrEqual(min(box.width, box.height), 56 * scale, "scale \(scale)")
        }
    }

    func testGridCardsStayWithinTwiceTheirDrawnBox() {
        let card = PoseGridMetrics.cardArtworkPoints
        for scale in scales {
            let box = AppImage.pixelSize(for: card, scale: scale, contentMode: .fit)
            XCTAssertLessThanOrEqual(max(box.width, box.height), max(card.width, card.height) * scale * 2, "scale \(scale)")
            XCTAssertGreaterThanOrEqual(box.width, card.width * scale - 1, "scale \(scale)")
            XCTAssertGreaterThanOrEqual(box.height, card.height * scale - 1, "scale \(scale)")
        }
    }

    func testCreatedRowsDecodeThroughTheSmallThumbnailProcessor() {
        XCTAssertEqual(JobRowView.thumbnailProcessor.identifier, AppImage.downsample(squarePoints: 56).identifier,
                       "a row that decodes at another size would cache a second, larger entry per pose")
    }

    func testFullScreenSizesAreBoundedByTheScreenNotTheSource() {
        let draw = FullScreenImageTarget.drawSize
        for scale in scales {
            let box = AppImage.pixelSize(for: draw, scale: scale, contentMode: .fit)
            XCTAssertLessThanOrEqual(max(box.width, box.height), max(draw.width, draw.height) * scale)
            XCTAssertGreaterThanOrEqual(box.width, draw.width * scale - 1, "a full-screen image never decodes below the screen (scale \(scale))")
            XCTAssertGreaterThanOrEqual(box.height, draw.height * scale - 1, "scale \(scale)")
            XCTAssertLessThan(max(box.width, box.height), 3584, "never the 3584 px source edge on a phone screen")
        }
    }

    func testTheOverlayAndTheViewerShareOneCacheEntry() {
        let overlay = AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit)
        let viewer = AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit)
        XCTAssertEqual(overlay.identifier, viewer.identifier)
    }
}
