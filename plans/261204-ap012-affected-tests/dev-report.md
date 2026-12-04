# AP-012 dev report — affected-tests selection

Branch `chore/ap012-affected-tests` (worktree `~/Git/ai-pose-ap012`), local only, not pushed. Task AP-012.

## Commits
- `06342e84` test: 25 fixture-repo cases + 4 real-map checks + N1 (red: `logs/red.log`, script/map missing)
- `1c38f4cc` test: readable failures, N1 proves no build/sim tool is called, bytecode untracked + ignored
- `fbac7154` feat: `scripts/affected-tests.sh`, `docs/qa/test-impact-map.yaml`, `IOS_VERIFY_AFFECTED_BASE` in ios-verify (green 28/28)
- test + feat: maestro file changes (red: `logs/red-maestro.log`, 3 failures; green 31/31, `logs/green.log`)
- feat: `maestro/run.sh` accepts repo-relative flow paths; QA README paragraph

## What it does
Stdout `IOS_VERIFY_ONLY_TESTING` / `MAESTRO_FLOWS` / `SERVER_CMD` (or `--json`), `unmapped: <path>` on stderr. Rules and the supported YAML subset are in the map header.
Additions beyond the packet: `always:` classes (the two architecture tests scan all sources, so any area hit adds them); a changed flow file selects that flow, any other maestro file (subflows, run.sh) selects every p0 flow; a deleted test/flow is never selected.

## Fix round (reviewer: CHANGES REQUIRED, `review.md`)
Red commits: `2ceb7236` (`logs/red-fix.log`: 22 FAIL + 2 ERROR), `1851e78a` (`logs/red-fix2.log`: 5 FAIL). Green: `e0241ad3`, 59/59 (`logs/green.log`).
- B1 classes come from declared `XCTestCase` classes (direct or via another declared test class), not file names; map `tests:` patterns match test file names; M5 proves every declared class is reachable via an area, `always` or `full_only`.
- B2 `ios-verify.sh` passes `--worktree`; n2-n6 run the real script in a fixture repo with stub build tools (no tool is ever called); `--check-env` now prints `selection:`.
- MAJOR1 dependents by type name, one hop (TL-approved): a changed Swift file's top-level types (>= 4 chars) and extended types select test files and source-file areas that mention them. No eligible type (only extensions, free functions, globals, tiny names) -> FULL. Types are read from the working file, HEAD and the merge base, so deleted files and renamed types still count. Golden r3-r5 on the real map: PoseServiceAdapter -> FeatureStateTests, LegacyDatabaseCompatibilityTests, CameraPickerServerSearchTests; PremiumGate -> Camera; APViewProbe -> CameraRatioViewport/Gallery/Paywall layout tests.
- MAJOR2 subflow change selects every flow reaching it through `runFlow` (nested too) plus p0; `run.sh`/unused subflow -> p0 only.
- MAJOR3 mutants killed (spot-checked by editing the code/map, then restoring): `...HEAD`->`..HEAD` (q1), ios-verify without `--worktree` (n3), drop `Job*` from jobs (r2, m5), empty `always` (r2, m5); earlier survivors (jobs->Camera tests/flows, shared branch, ios-verify NONE/class list) are covered by r1/r2/n2/n4.
- MAJOR4 `--pre-merge` prints FULL whenever anything iOS is selected (docs-only stays NONE); README says so.
- Minor: `SCRIPT_TESTS` printed when the selector, its tests or the map change; README warns not to pass an empty `$MAESTRO_FLOWS` to `run.sh` (it would run all 76 flows); `AP*` replaced by explicit names.

## Limits (also in the README)
One hop: a test that reaches a changed type only through an intermediate source file is not found (hence `--pre-merge` = FULL). Matching is by name, comments included, so generic type names over-select (accepted). Shared files that mention a changed type are not followed. Map upkeep is manual; M1-M5 and the golden cases catch rot.

## Real history (map applied from this branch, cwd = detached checkout at the range end)
| Range | IOS_VERIFY_ONLY_TESTING | Flows |
|-------|-------------------------|-------|
| 3b84b03b..5b156171 (build 32) | FULL (Core, pbxproj, ios-verify.sh touched) | 35 p0 |
| 3b84b03b..635d8380 (AP-011) | FULL, only because `project.pbxproj` changed (new test file) | 34 p0 |
| 635d8380~1..635d8380 (docs only) | NONE | none |
| 9402c2c5~1..9402c2c5 (test only) | JobDetailLatencyTests | none |
| 04a7ebe1~1..04a7ebe1 (JobRowView + test) | 12: 10 Jobs/AddPose + 2 architecture | TC-EXT-001/003/005/008 |
| 8415d6e4~1..8415d6e4 (JobDetailPresenter + tests) | 12, same set | same 4 |
| 6d474461~1..6d474461 (JobsService + JobsServiceTests) | 42 classes (the Jobs set plus tests of files that mention JobsService types: poses, camera, ...) | 16 flows (TC-EXT + BRW/DET/SAV...) |
The last row is the visible cost of type-reference selection: it was 12 classes / 4 flows before, now wider because other files name those types. This is deliberate over-selection.

## Integration (no sim, no build)
- `IOS_VERIFY_AFFECTED_BASE` unset: block skipped; n6 asserts no `affected`/`selection:` output and that an explicit `IOS_VERIFY_ONLY_TESTING` still wins.
- Clean tree, `BASE=HEAD` -> NONE, exit 0, no build tool called (n2). Dirty Jobs file, `BASE=HEAD` -> the Jobs classes, not NONE (n3). FULL keeps the full run (n5). Bad ref -> exit 1 naming the ref (n1).
- `run.sh` keeps its default; repo-relative flow paths are rewritten. Not run against a simulator. `check-traceability.sh`: OK (76 flows).
- `npx vitest related` was not executed (command string only).

## Round 2 (reviewer: CHANGES REQUIRED, 2 MAJOR)
Red `5f5e2b7b` (`logs/red-r2.log`: 74 tests, 12 FAIL). Green `621cc5c1` + docs (`logs/green-r2.log`: 75/75).
- R2-M1: FULL no longer overwrites flows (`flows | p0`), also with `--pre-merge`; u1/u2.
- R2-M2: top-level `func`/`let`/`var` names (>= 4 chars) are tracked next to the types; type name < 4 chars -> FULL; non-private `extension` of a type not declared in the repo -> FULL; `private`/`fileprivate` extensions are file-scoped and do not force FULL (the real tree has `private extension URLError` in PosesFeature.swift and `NSLock` in PoseServiceAdapter.swift; blanket FULL would have sent both files to FULL). Golden r6 `routeTryPoseToCamera` -> CameraLastPoseTests + FeatureStateTests on the real map. r6 is a regression golden, not a red test (it was already green in the red run); the red proof is v1/v1b (option 1 of the TL note).
- PM over-selection items: (1) `project.pbxproj` that only registers .swift files -> those files analysed, else FULL; (2) flows come from the changed file's area and runFlow chains only, unit tests keep the type-reference hop; (3) infrastructure types are still scanned.

### Acceptance: 17 most recent iOS commits (`git log --no-merges -n 17 5b156171 -- mobile/iosApp/iosApp`) + 9402c2c5, a8869970, 6d474461, da2fcccf
Each row is `affected-tests.sh <commit>~1` run from a detached checkout of the commit (script and map copied from this branch). Percent = classes / 115, flows / 76.
| Commit | Subject | Unit | Classes | Flows |
|--------|---------|------|---------|-------|
| fbea5359 | chore(release): bump to 1.1.1 build 32 | FULL | 115 (100%) | 35 (46%) |
| 04a7ebe1 | test(ios): assert the row's image request carries the d | sel | 12 (10%) | 4 (5%) |
| 6d474461 | fix(ios): clamp the resume wait to one poll interval an | sel | 42 (36%) | 4 (5%) |
| 405d89da | fix(ios): original-photo viewer draws the skeleton in t | sel | 102 (88%) | 22 (28%) |
| bf4da8ba | feat(ios): original-photo viewer over the camera with a | sel | 87 (75%) | 21 (27%) |
| c2034b24 | feat(ios): camera original-photo viewer state and zoom/ | sel | 87 (75%) | 21 (27%) |
| e34d0190 | fix(ios): arm the entitlement sync only after a purchas | sel | 106 (92%) | 45 (59%) |
| 302b7da2 | test(maestro): Create pose paywall flow retries a lost  | FULL | 115 (100%) | 45 (59%) |
| 8415d6e4 | fix(ios): scope the job detail presenter to the session | sel | 12 (10%) | 4 (5%) |
| 09f545c0 | fix(ios): signed-out Create state, card camera returns  | FULL | 115 (100%) | 52 (68%) |
| f7f57180 | fix(ios): open the job pose detail at once, refresh Job | sel | 97 (84%) | 4 (5%) |
| a7d2750b | test(ios): jobs detail latency tests against the curren | sel | 42 (36%) | 4 (5%) |
| 3b84b03b | chore(release): bump to 1.1.1 build 31 | FULL | 115 (100%) | 34 (44%) |
| 8605dc54 | feat(ios): real photo-to-outline hero, compact Create c | FULL | 115 (100%) | 40 (52%) |
| b0c92e6d | feat(ios): handle 503 entitlement unavailable and retry | FULL | 115 (100%) | 34 (44%) |
| a8869970 | fix(ios): keep the Premium tag whole at accessibility t | sel | 14 (12%) | 0 (0%) |
| 34ca1233 | feat(ios): gate Create pose behind Premium, free camera | FULL | 115 (100%) | 44 (57%) |
| 9402c2c5 | test(ios): cover the cross-detail late guide race and t | sel | 1 (0%) | 0 (0%) |
| da2fcccf | fix(camera): give the adjust-guide button a pose glyph | sel | 61 (53%) | 21 (27%) |


### Timing full vs selective: NOT measured
Attempt at 6d474461 (42 classes / 4 flows vs full / p0) under a slot-1 lease failed before any test ran: `build-for-testing` stops with `GoogleService-Info.plist` missing (gitignored file, absent in a fresh worktree), and the Maestro calls used the old `run.sh` without repo-relative path support. After the attempt `df` was 3 GiB (< 5 GiB rule), so I did not retry. Lease returned. Reference only: a full unit run executed 1250 tests in about 93 s of test time (stale log from another run, not a measurement of this change).
To measure: copy the plist into the worktree, free disk to >= 5 GiB, rerun `/tmp/meas.sh`-style sequence (selective first, then full).


## Round 3 (reviewer R3-M1)
Red `756d4e2b` (`logs/red-r3.log`: 80 tests, 2 FAIL = y1/y2). Green: this commit, 80/80 (`logs/green-r3.log`).
- R3-M1: a pbxproj diff that only reordered lines (e.g. swapping the RevenueCat script and Sources `buildPhases`) produced an empty name set and was dropped, giving NONE. `pbxproj_files` now removes the file-registration lines from both versions and requires the remainder, in order, to be identical; an empty result is also `None` (FULL). y1: reorder is FULL with and without `--pre-merge`; y2: registration plus reorder in one diff is FULL.
- Guards for the three surviving mutants (green on arrival by design, no code change): y3 ghost registration -> FULL, y4 uncommitted pbxproj build-setting change with `--worktree` -> FULL, y5 `extension` of a short in-repo type -> FULL.
- Timing measurement: still pending (disk).
