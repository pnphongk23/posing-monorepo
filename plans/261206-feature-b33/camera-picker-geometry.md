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

## Results on sim 7CC9393C (ai-pose-test), DerivedData /tmp/dd-shared, commit d605a5a5
Build: `xcodebuild build-for-testing`, then `test-without-building`, `-parallel-testing-enabled NO`.

| Run | Scope | Result | Time |
|---|---|---|---|
| 1 | `-only-testing:iosAppTests/CameraPickerSheetGeometryTests` | pass | 1.123 s test (27 s wall, includes sim warm-up) |
| 2 | same | pass | 1.045 s (12 s wall) |
| 3 | same | pass | 1.041 s (11 s wall) |
| 4 | full `iosAppTests` (1262 tests) | pass, 0 failures; this test 0.931 s | 112 s wall |
| 5 | full `iosAppTests` (1262 tests) | pass, 0 failures; this test 0.933 s | 104 s wall |

In both full runs the test ran right after `CameraPickerServerSearchTests` (`testTheSearchUsesTheFirstWindowOnly` was the last test started before it).
The 5b156171 reruns were skipped by decision of the lead.

## Conclusion
Not reproducible: 5/5 green on d605a5a5 on this simulator, alone and inside the full suite. Together with the
AP-013 affected run (1345/0) it is flaky or environment-bound, not a code regression: the range changes only
`JobsService.swift` (see above). It stays unexplained which condition made it red once on main.

## Proposed hardening (not applied, no assert loosened)
The test paints `CameraScreen` and waits fixed `0.5 s + 0.2 s` (`CameraFeatureTests.swift`, `renderSheet()`) for the
sheet's `.task` to load and the sheet to animate in. A slow or busy host can render before the sheet is drawn, which
gives exactly the observed first failure ("the sheet is drawn over the canvas" = no row narrower than half width).
Replace the two sleeps with a bounded poll: loop `RunLoop.main.run(until: +0.05)` + `layoutIfNeeded()` up to ~5 s
until the bitmap shows a sheet top (first row with < half-width ink), then take the measurement. The thresholds
(80 pt block, chips + 60) stay as they are.
