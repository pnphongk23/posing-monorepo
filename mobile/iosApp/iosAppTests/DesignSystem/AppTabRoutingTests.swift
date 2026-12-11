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

    // MARK: - Account tab (TC-NAV-A..D)

    private func names(_ tabs: [AppTab]) -> [String] { tabs.map { String(describing: $0) } }

    /// The Account tab is the last pill tab. Read through the pill so a missing tab fails on the
    /// assertion that names the behaviour.
    private func accountTab(extractEnabled: Bool, file: StaticString = #filePath, line: UInt = #line) -> AppTab? {
        guard let last = AppTab.pillTabs(extractEnabled: extractEnabled).last, String(describing: last) == "account" else {
            XCTFail("the dock's last pill tab must be Account (extract \(extractEnabled))", file: file, line: line)
            return nil
        }
        return last
    }

    func testTCNAVA1DockPillIsCreateLibraryExploreAccountAndDropsCreateWhileExtractionIsOff() {
        XCTAssertEqual(names(AppTab.pillTabs(extractEnabled: true)), ["create", "library", "explore", "account"])
        XCTAssertEqual(names(AppTab.pillTabs(extractEnabled: false)), ["library", "explore", "account"])
    }

    func testTCNAVA2AccountResolvesToItselfForBothFlagValuesAndLaunchIsUnchanged() {
        for flag in [true, false] {
            guard let account = accountTab(extractEnabled: flag) else { continue }
            XCTAssertEqual(AppTabRouting.resolved(account, extractEnabled: flag), account, "extract \(flag)")
        }
        XCTAssertEqual(AppTabRouting.launchTab(extractEnabled: true), .create)
        XCTAssertEqual(AppTabRouting.launchTab(extractEnabled: false), .explore)
    }

    func testTCNAVA3AccountDockItemIsPersonAccountDockAccount() {
        guard let account = accountTab(extractEnabled: true) else { return }
        let item = NeoDockTabBar.presentation(of: account)
        XCTAssertEqual(item.icon, "person")
        XCTAssertEqual(item.label, "Account")
        XCTAssertEqual(item.identifier, "dock.account")
    }

    func testTCNAVB1AccountHubAsTabRootHasNoBackAndTheTitleAccount() {
        XCTAssertEqual(APAccountHub.title, "Account")
        XCTAssertFalse(APAccountHub.showsBack, "a tab root has nothing to go back to")
    }

    func testTCNAVC1MoreMenuIsJobsWithItsCountThenSavedAndNeverSettings() {
        let on = APMoreMenuSpec.rows(pendingJobs: 3, extractEnabled: true)
        XCTAssertEqual(on.map(\.title), ["Jobs", "Saved"])
        XCTAssertEqual(on.map(\.systemImage), ["circle.dotted", "bookmark"])
        XCTAssertEqual(on.first?.badge, 3, "Jobs carries the pending count")
        XCTAssertNil(on.last?.badge, "Saved has no badge")

        XCTAssertNil(
            APMoreMenuSpec.rows(pendingJobs: 0, extractEnabled: true).first?.badge,
            "no pill while nothing is pending"
        )
        XCTAssertEqual(
            APMoreMenuSpec.rows(pendingJobs: 2, extractEnabled: false).map(\.title), ["Saved"],
            "Jobs follows the extraction flag the way Create does; Saved is always there"
        )
        for flag in [true, false] {
            XCTAssertFalse(APMoreMenuSpec.rows(pendingJobs: 1, extractEnabled: flag).map(\.title).contains("Settings"))
        }
    }

    func testTCNAVD1CameraCloseFromAccountReturnsToAccountWithAndWithoutCreate() {
        for flag in [true, false] {
            guard let account = accountTab(extractEnabled: flag) else { continue }
            var back = APCameraReturn(launchTab: AppTabRouting.launchTab(extractEnabled: flag))
            back.tabChanged(to: account)
            back.tabChanged(to: .camera)
            XCTAssertEqual(back.closed(extractEnabled: flag), account, "extract \(flag)")
        }
    }

    func testTCNAVD2DetailOpenedFromAccountIsReplayedOnTheAccountTab() {
        for flag in [true, false] {
            guard let account = accountTab(extractEnabled: flag) else { continue }
            var slot = PosesResumeSlot()
            var back = APCameraReturn(launchTab: AppTabRouting.launchTab(extractEnabled: flag))
            back.tabChanged(to: account)
            back.openedFromDetail()
            back.tabChanged(to: .camera)
            slot.cameraClosed(after: .poseDetail(detail("p1")))
            XCTAssertEqual(back.closed(extractEnabled: flag), account)
            XCTAssertEqual(back.resumePose(for: account, slot: slot)?.pose.id, "p1", "extract \(flag)")
            XCTAssertNil(back.resumePose(for: .explore, slot: slot))
        }
    }

    /// `AppFeatureRoot` builds the Account tab's `PosesViewModel` inline, exactly like Create, Library and
    /// Explore, and re-runs that expression on every root render (entitlement sync, sign-in, appearance).
    /// Only a `@StateObject` keeps the first model alive across those renders; a plain `let` hands the
    /// pushed Saved list and detail a new, never-loaded model each time. A hosted SwiftUI view cannot
    /// expose which instance it holds in this test host, so the composition is pinned at source level
    /// (same approach as `testDetailExposesSingleSaveIdentifier`).
    ///
    /// Mutation target: turn `@StateObject var posesModel` back into `let posesModel`.
    func testTCNAVE1AccountRootKeepsItsPosesModelAcrossRootRenders() throws {
        let iosApp = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("iosApp")
        let settings = try String(contentsOf: iosApp.appendingPathComponent("Features/Support/SettingsScreen.swift"), encoding: .utf8)
        let root = try String(contentsOf: iosApp.appendingPathComponent("Features/AppFeatureRoot.swift"), encoding: .utf8)

        XCTAssertTrue(
            settings.contains("@StateObject var posesModel: PosesViewModel"),
            "the model the root builds inline must be owned by the screen, as Library and Explore own theirs"
        )
        XCTAssertFalse(settings.contains("let posesModel"), "a plain let is rebuilt on every root render")
        XCTAssertTrue(
            root.contains("SettingsScreen(\n                        posesModel: PosesViewModel("),
            "the root still builds the Account model inline, which is why ownership has to live in the screen"
        )
    }
}
