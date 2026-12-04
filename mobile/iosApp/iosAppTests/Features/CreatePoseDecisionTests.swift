import XCTest
@testable import iosApp

@MainActor
final class CreatePoseDecisionTests: XCTestCase {
    func testTheDecisionAsksForSessionThenPaywallThenUploads() {
        XCTAssertEqual(CreatePoseSubmitDecision.decide(hasSession: false, needsPaywall: true), .askSignIn)
        XCTAssertEqual(CreatePoseSubmitDecision.decide(hasSession: false, needsPaywall: false), .askSignIn)
        XCTAssertEqual(CreatePoseSubmitDecision.decide(hasSession: true, needsPaywall: true), .showPaywall)
        XCTAssertEqual(CreatePoseSubmitDecision.decide(hasSession: true, needsPaywall: false), .upload)
    }

    func testAnEntitledCustomerGetsActivatingNotAPaywallOn402() {
        var paywalls = 0
        var serverPaywalls = 0
        var gate = CreatePoseGate()
        gate.showPaywall = { paywalls += 1 }
        gate.showPaywallForServerDecline = { serverPaywalls += 1 }

        gate.isEntitled = { true }
        XCTAssertEqual(gate.handleServerDecline(), .activating)
        XCTAssertEqual(serverPaywalls, 0, "someone who just paid is not sent back to the paywall")

        gate.isEntitled = { false }
        XCTAssertEqual(gate.handleServerDecline(), .paywall)
        XCTAssertEqual(serverPaywalls, 1)
        XCTAssertEqual(paywalls, 0, "a server decline has its own funnel source")
    }

    func testServerDeclineHasItsOwnAnalyticsSource() {
        XCTAssertEqual(PaywallTrigger.createPoseServerDecline.rawValue, "create_pose_server_402")
        XCTAssertNotEqual(PaywallTrigger.createPoseServerDecline, .createPose)
    }

    func testACameraButtonOnACardHasNoDetailToComeBackTo() {
        let request = CameraPoseRequest(pose: NativePose(
            id: "p1", name: "p1", category: "Standing", imageURL: nil, instructions: [], isSaved: false
        ), isPrivate: true)
        XCTAssertEqual(CameraOpenSource.detail.entry(for: request), .poseDetail(request))
        XCTAssertEqual(CameraOpenSource.card.entry(for: request), .home)

        var slot = PosesResumeSlot()
        slot.cameraClosed(after: CameraOpenSource.card.entry(for: request))
        XCTAssertNil(slot.targetToRestore, "closing a card's camera must not push a detail nobody opened")
        slot.cameraClosed(after: CameraOpenSource.detail.entry(for: request))
        XCTAssertEqual(slot.targetToRestore, request)
    }
}
