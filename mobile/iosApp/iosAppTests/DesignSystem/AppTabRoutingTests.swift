import XCTest
@testable import iosApp

final class AppTabRoutingTests: XCTestCase {
    private func detail(_ id: String) -> CameraPoseRequest {
        CameraPoseRequest(pose: NativePose(
            id: id, name: id, category: "Standing", imageURL: nil, instructions: [], isSaved: false
        ))
    }

    func testLaunchLandsOnCreateAndOnExploreWhileExtractionIsOff() {
        XCTAssertEqual(AppTabRouting.launchTab(extractEnabled: true), .create)
        XCTAssertEqual(AppTabRouting.launchTab(extractEnabled: false), .explore)
    }

    func testCreateIsUnreachableWhileExtractionIsOff() {
        XCTAssertEqual(AppTabRouting.resolved(.create, extractEnabled: false), .explore)
        XCTAssertEqual(AppTabRouting.resolved(.create, extractEnabled: true), .create)
        XCTAssertEqual(AppTabRouting.resolved(.library, extractEnabled: false), .library)
    }

    func testClosingTheCameraReturnsToTheTabItWasOpenedFrom() {
        for opened in [AppTab.create, .library, .explore] {
            var back = APCameraReturn(launchTab: .create)
            back.tabChanged(to: opened)
            back.tabChanged(to: .camera)
            XCTAssertEqual(back.closed(extractEnabled: true), opened, "camera opened from \(opened)")
        }
    }

    func testDetailIsReplayedOnlyOnTheTabTheCameraCameFrom() {
        var slot = PosesResumeSlot()
        var back = APCameraReturn(launchTab: .create)
        back.tabChanged(to: .library)
        back.openedFromDetail()
        back.tabChanged(to: .camera)
        slot.cameraClosed(after: .poseDetail(detail("p1")))
        XCTAssertEqual(back.closed(extractEnabled: true), .library)

        XCTAssertEqual(back.resumePose(for: .library, slot: slot)?.pose.id, "p1")
        XCTAssertNil(back.resumePose(for: .explore, slot: slot))
        XCTAssertNil(back.resumePose(for: .create, slot: slot))
    }

    func testCreateOriginFallsBackToExploreWhenTheFlagTurnsOffDuringCamera() {
        var back = APCameraReturn(launchTab: .create)
        back.tabChanged(to: .camera)
        back.extractionFlagChanged(extractEnabled: false)
        XCTAssertEqual(back.closed(extractEnabled: false), .explore)
    }

    func testHomeEntryReplaysNothing() {
        var slot = PosesResumeSlot()
        var back = APCameraReturn(launchTab: .explore)
        back.tabChanged(to: .camera)
        slot.cameraClosed(after: .home)
        _ = back.closed(extractEnabled: true)
        XCTAssertNil(back.resumePose(for: .explore, slot: slot))
    }
}
