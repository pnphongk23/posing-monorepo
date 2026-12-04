import XCTest
@testable import iosApp

/// The Library shows only the segments the configuration allows, and never leaves the user on a hidden one.
final class LibrarySegmentTests: XCTestCase {
    func testAllSegmentsWhenEverythingIsOn() {
        XCTAssertEqual(LibrarySegment.visible(extractEnabled: true, accountEnabled: true),
                       [.saved, .created, .shots])
    }

    func testExtractionOffHidesCreated() {
        XCTAssertEqual(LibrarySegment.visible(extractEnabled: false, accountEnabled: true), [.saved, .shots])
    }

    func testAccountOffHidesSaved() {
        XCTAssertEqual(LibrarySegment.visible(extractEnabled: true, accountEnabled: false), [.created, .shots])
    }

    func testShotsIsAlwaysThere() {
        XCTAssertEqual(LibrarySegment.visible(extractEnabled: false, accountEnabled: false), [.shots])
    }

    func testHiddenSegmentFallsBackToFirstVisible() {
        XCTAssertEqual(LibrarySegment.resolved(.created, extractEnabled: false, accountEnabled: true), .saved)
        XCTAssertEqual(LibrarySegment.resolved(.saved, extractEnabled: false, accountEnabled: false), .shots)
    }

    func testVisibleSegmentIsKept() {
        XCTAssertEqual(LibrarySegment.resolved(.shots, extractEnabled: true, accountEnabled: true), .shots)
    }
}
