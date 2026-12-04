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

## Real history (map applied from this branch, cwd = detached checkout at the range end)
| Range | IOS_VERIFY_ONLY_TESTING | Flows |
|-------|-------------------------|-------|
| 3b84b03b..5b156171 (build 32 range, `--pre-merge`) | FULL (Core, pbxproj, ios-verify.sh touched) | 35 p0 flows |
| 3b84b03b..635d8380 (AP-011) | FULL — only because `project.pbxproj` changed (new test file added) | 35 p0 flows |
| 635d8380~1..635d8380 (docs only) | NONE | none |
| 9402c2c5~1..9402c2c5 (test only) | JobDetailLatencyTests | none |
| 6d474461~1..6d474461 (JobsService + JobsServiceTests) | 10 Jobs/AddPose classes + 2 architecture tests | TC-EXT-001/003/005/008 |
| 04a7ebe1~1..04a7ebe1 (JobRowView + test) | same as above | same |
Note for TL: a pbxproj edit (adding a file to the target) always forces FULL, which is what the rule says; AP-011's f7f57180/a7d2750b were such commits. A feature source change selects the whole area, not only the class that mirrors the file.

## Integration (no sim, no build)
- `IOS_VERIFY_AFFECTED_BASE` unset: the new block is skipped (`-n` guard); `--check-env` output unchanged.
- `IOS_VERIFY_AFFECTED_BASE=HEAD scripts/ios-verify.sh --check-env` -> `affected: NONE`, exit 0 before any slot work. `=HEAD~3` -> FULL, continues normally. Bad ref -> exit 1 naming the ref (test N1).
- `run.sh`: with no flow args behaviour is identical; only args starting with `mobile/iosApp/maestro/` are rewritten. Not run against a simulator (no sim used for this task).
- `check-traceability.sh`: `traceability OK (76 flows)`.

## Not covered / limits
- Selection is by file location, not by call graph; cross-area dependencies live only in `shared`/`always`. Map upkeep is manual (M1-M4 keep it from rotting).
- `npx vitest related` was not executed (output string only); server tests were not touched.
