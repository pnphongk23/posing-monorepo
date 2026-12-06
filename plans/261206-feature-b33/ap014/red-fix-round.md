# Fix round RED (62908063 test commit, source = stub seams, merged on main 834557b7)

Run: `IOS_VERIFY_SLOT=1 IOS_VERIFY_ONLY_TESTING=GuestSavedMergeTests,GuestSavedStoreTests,PoseSessionBookmarkTests,SessionScopeCoordinatorTests` — 52 tests, 14 failed assertions, log `red-fix-round.log`.

| Test | Result | Reason |
|---|---|---|
| GuestSavedMergeTests.testUnknownRouteNotFoundThroughTheRealClientKeepsThePose | FAIL | "Route not found" dropped the pose (M1) |
| GuestSavedMergeTests.testSecondSessionMergesWhatTheFirstOneLeftBehind | FAIL | second session shared the old run (MINOR 1) |
| GuestSavedMergeTests.testAPoseSavedAgainWhileItsPutWasOutStaysOnTheDevice | FAIL | confirmation removed the newer save (MINOR 2) |
| GuestSavedStoreTests.testAWriteThatFailsIsReportedAndLeavesTheListAsItWas | FAIL | write failure swallowed (MINOR 4) |
| PoseSessionBookmarkTests.testGuestSaveThatCannotBeWrittenIsReportedByTheModel | FAIL | save reported as done (MINOR 4) |
| PoseSessionBookmarkTests.testMergeThatLandsWhileTheListIsStillLoadingReadsAgain | FAIL | no second read while loading (M2) |
| PoseSessionBookmarkTests.testPickerSavedChipReloadsWhenTheSessionChangesWithTheSheetOpen | FAIL | same task key for guest and signed-in (M3) |
| PoseSessionBookmarkTests.testSignedInSaveOrUnsaveRetiresTheGuestCopyOfThatPose | FAIL | guest copy kept after an account save/unsave (MINOR 3) |
| SessionScopeCoordinatorTests.testSignInStartsTheGuestMergeAndSignOutDoesNot | FAIL (test bug) | the test signed out before the launch merge had checked the session, so only one merge was counted; the test now waits for the launch merge first. This one is coverage for the existing wiring (MINOR 6), not new behaviour |

Pass in RED by design (the existing behaviour already holds): "Pose not found" drops, non-JSON 404 keeps, sign-out shows the guest list, signed-in reader does not see guest saves, community read does not wait for the merge.
