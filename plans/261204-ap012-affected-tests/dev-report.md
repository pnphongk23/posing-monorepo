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
