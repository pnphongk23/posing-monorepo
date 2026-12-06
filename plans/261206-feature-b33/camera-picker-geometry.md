# CameraPickerSheetGeometryTests.testTheResultsFillThePanelBelowTheChips: static triage

Test: `mobile/iosApp/iosAppTests/Features/CameraFeatureTests.swift:4587-4636` (renders `CameraScreen` in a
`UIHostingController`, 393x852, light, waits 0.5 s + 0.2 s for the catalogue `.task`, then measures ink rows).
Failure: `XCTUnwrap` at the first assertion ("the sheet is drawn over the canvas").

## Range 5b156171 (green) .. d605a5a5 (red)
`git diff --stat 5b156171 d605a5a5 -- mobile/iosApp/iosApp mobile/iosApp/iosAppTests` shows only two files:
`Features/Jobs/JobsService.swift` (+48/-3, refresh cancellation / transient retry) and
`iosAppTests/Features/JobsServiceTests.swift`. Neither `CameraFeature.swift` nor any theme/shared view changed
(`grep` finds no `JobsService` use in `CameraFeature.swift`).

Suspect commits in the range (all JobsService): 608cbf96, fc10f0f5, b8a7047d. None is on the camera path.

## Conclusion so far
No code commit in the range can change what the camera sheet paints, so a code regression is unlikely. The
likelier cause is environmental or timing: the test depends on fixed sleeps (0.5 s / 0.2 s) for an async catalogue
load, on the simulator that hosts the unit run, and on "sheet top = first row with < half-width ink", which is
sensitive to simulator size/safe area, appearance and load. To confirm, once a slot is free: run only this test
(`-only-testing:iosAppTests/CameraPickerSheetGeometryTests`) 3 times on d605a5a5, then on 5b156171 on the same
sim 7CC9393C. If red at both, it is environment (compare sim runtime/size with the one that ran build 32); if
green at 5b156171 and red at d605a5a5, bisect the 3 JobsService commits plus the 2 merges. Not run yet (no slot).
