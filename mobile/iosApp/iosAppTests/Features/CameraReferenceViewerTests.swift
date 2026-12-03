import XCTest
@testable import iosApp

/// The original-photo viewer's arithmetic: fit, zoom range, drag limits, badge and swipe-down.
final class CameraReferenceMathTests: XCTestCase {
    private let screen = CGSize(width: 400, height: 800)

    func testAPortraitPhotoFitsWholeInsideTheScreen() {
        let fitted = CameraReferenceMath.fittedSize(image: CGSize(width: 1000, height: 1000), in: screen)
        XCTAssertEqual(fitted, CGSize(width: 400, height: 400), "a square photo is letterboxed, not cropped")

        let tall = CameraReferenceMath.fittedSize(image: CGSize(width: 300, height: 1200), in: screen)
        XCTAssertEqual(tall, CGSize(width: 200, height: 800), "a tall photo is pillarboxed to the full height")
    }

    func testTheSkeletonFillsThePhotosFittedBoxWhateverItsOwnRatio() {
        let screen = CGSize(width: 393, height: 852)
        // A 2:3 photo is 393×589.5 on screen; its 3:4 skeleton must be stretched to the same box instead
        // of fitting itself to 393×524 and sitting ~33 pt off.
        let portrait = CameraReferenceMath.skeletonFrame(photo: CGSize(width: 1000, height: 1500), in: screen)
        XCTAssertEqual(portrait.width, 393, accuracy: 0.01)
        XCTAssertEqual(portrait.height, 589.5, accuracy: 0.01)

        // A landscape photo is letterboxed, and so is its skeleton.
        let landscape = CameraReferenceMath.skeletonFrame(photo: CGSize(width: 1600, height: 900), in: screen)
        XCTAssertEqual(landscape.width, 393, accuracy: 0.01)
        XCTAssertEqual(landscape.height, 221.06, accuracy: 0.01)

        XCTAssertEqual(CameraReferenceMath.skeletonFrame(photo: .zero, in: screen), .zero)
    }

    func testDegenerateSizesFitToNothing() {
        XCTAssertEqual(CameraReferenceMath.fittedSize(image: .zero, in: screen), .zero)
        XCTAssertEqual(CameraReferenceMath.fittedSize(image: CGSize(width: 10, height: 10), in: .zero), .zero)
    }

    func testZoomStaysBetweenOneAndFive() {
        XCTAssertEqual(CameraReferenceMath.clampedScale(0.4), 1)
        XCTAssertEqual(CameraReferenceMath.clampedScale(2.5), 2.5)
        XCTAssertEqual(CameraReferenceMath.clampedScale(9), 5)
    }

    /// Unzoomed there is nothing to drag; zoomed, the photo may travel only until its edge meets the screen's.
    func testOffsetIsClampedSoNoEdgeIsDraggedIntoTheFrame() {
        let fitted = CGSize(width: 400, height: 400)
        let far = CGSize(width: 500, height: -500)

        XCTAssertEqual(
            CameraReferenceMath.clampedOffset(far, scale: 1, fitted: fitted, container: screen),
            .zero, "unzoomed: centred"
        )
        // 2×: 800 wide on a 400 screen → ±200 across; 800 tall on a 800 screen → no vertical travel.
        XCTAssertEqual(
            CameraReferenceMath.clampedOffset(far, scale: 2, fitted: fitted, container: screen),
            CGSize(width: 200, height: 0)
        )
        // 4×: 1600 × 1600 → ±600 across, ±400 up and down.
        XCTAssertEqual(
            CameraReferenceMath.clampedOffset(far, scale: 4, fitted: fitted, container: screen),
            CGSize(width: 500, height: -400), "x is inside ±600 and kept; y is cut to -400"
        )
        XCTAssertEqual(
            CameraReferenceMath.clampedOffset(CGSize(width: 900, height: 0), scale: 4, fitted: fitted, container: screen).width,
            600
        )
        XCTAssertEqual(
            CameraReferenceMath.clampedOffset(CGSize(width: 50, height: 20), scale: 4, fitted: fitted, container: screen),
            CGSize(width: 50, height: 20), "inside the limits it is left alone"
        )
    }

    func testBadgeShowsOnlyWhileZoomed() {
        XCTAssertNil(CameraReferenceMath.badge(for: 1))
        XCTAssertNil(CameraReferenceMath.badge(for: 1.005))
        XCTAssertEqual(CameraReferenceMath.badge(for: 2), "2.0×")
        XCTAssertEqual(CameraReferenceMath.badge(for: 3.46), "3.5×")
    }

    func testSwipeDownClosesOnlyWhenUnzoomedAndFarEnough() {
        XCTAssertTrue(CameraReferenceMath.shouldDismiss(translationY: 160, scale: 1))
        XCTAssertFalse(CameraReferenceMath.shouldDismiss(translationY: 60, scale: 1), "too short")
        XCTAssertFalse(CameraReferenceMath.shouldDismiss(translationY: 160, scale: 2), "zoomed, a drag pans")
        XCTAssertFalse(CameraReferenceMath.shouldDismiss(translationY: -160, scale: 1), "upward never closes")
    }
}

/// The viewer's open / close rules on the camera model.
@MainActor
final class CameraReferenceViewerModelTests: XCTestCase {
    private func readyModel(hasGuide: Bool = true) -> CameraViewModel {
        let model = CameraViewModel(settingsStore: InMemoryCameraSettingsStore())
        model.coordinator.onPermissionResult(.authorized)
        model.guideAppeared(hasGuide: hasGuide)
        return model
    }

    func testItOpensOnlyForAPoseWithASourcePhoto() {
        let noPose = readyModel(hasGuide: false)
        noPose.openReferenceViewer(hasReferenceImage: true)
        XCTAssertFalse(noPose.showReferenceViewer, "no pose, nothing to show")

        let noPhoto = readyModel()
        noPhoto.openReferenceViewer(hasReferenceImage: false)
        XCTAssertFalse(noPhoto.showReferenceViewer, "a pose without imageURL leaves the button dead")

        let model = readyModel()
        model.openReferenceViewer(hasReferenceImage: true)
        XCTAssertTrue(model.showReferenceViewer)
        model.closeReferenceViewer()
        XCTAssertFalse(model.showReferenceViewer)
    }

    func testOpeningItCancelsARunningCountdown() {
        let model = readyModel()
        model.setTimerSetting(.threeSeconds)
        model.capture()
        XCTAssertNotNil(model.timerCountdown)

        model.openReferenceViewer(hasReferenceImage: true)

        XCTAssertNil(model.timerCountdown, "a countdown must not fire the shutter behind the viewer")
        XCTAssertTrue(model.showReferenceViewer)
    }

    func testChangingThePoseClosesIt() {
        let model = readyModel()
        model.openReferenceViewer(hasReferenceImage: true)
        model.guideDidChange(hasGuide: true)
        XCTAssertFalse(model.showReferenceViewer, "the next pose's photo is not the one on screen")
    }

    func testOtherSurfacesTakeTheScreenFromIt() {
        let picker = readyModel()
        picker.openReferenceViewer(hasReferenceImage: true)
        picker.openPosePicker()
        XCTAssertFalse(picker.showReferenceViewer)
        XCTAssertTrue(picker.showPosePicker)

        let tools = readyModel()
        tools.openReferenceViewer(hasReferenceImage: true)
        tools.openCameraTools()
        XCTAssertFalse(tools.showReferenceViewer)

        let adjust = readyModel()
        adjust.openReferenceViewer(hasReferenceImage: true)
        adjust.openGuideAdjust()
        XCTAssertFalse(adjust.showReferenceViewer)
    }

    func testOpeningItClosesTheOthers() {
        let model = readyModel()
        model.openGuideAdjust()
        model.openReferenceViewer(hasReferenceImage: true)
        XCTAssertTrue(model.showReferenceViewer)
        XCTAssertFalse(model.showGuideAdjust)
    }

    func testAdjustSkeletonClosesTheViewerAndOpensTheSheet() {
        let model = readyModel()
        model.openReferenceViewer(hasReferenceImage: true)
        model.adjustSkeletonFromViewer()
        XCTAssertFalse(model.showReferenceViewer)
        XCTAssertTrue(model.showGuideAdjust)
    }

    /// Opening and closing the viewer never touches the capture side: the camera can shoot the moment it
    /// closes.
    func testViewerDoesNotChangeCaptureReadiness() {
        let model = readyModel()
        let before = model.cameraControlsEnabled
        model.openReferenceViewer(hasReferenceImage: true)
        XCTAssertEqual(model.cameraControlsEnabled, before)
        model.closeReferenceViewer()
        XCTAssertEqual(model.cameraControlsEnabled, before)
    }
}
