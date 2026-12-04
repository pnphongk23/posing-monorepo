# AP-012 test plan — affected-tests selection (written before code)

Runner: python `unittest` (`python3 -I -m unittest discover scripts/tests`), no new dependency, no simulator.
Each case builds a throwaway git repo (fixture tree + fixture map), makes the diff, and runs the real
`scripts/affected-tests.sh` with `--map <fixture map>` from inside that repo. Output contract: stdout is
`KEY=value` lines (`IOS_VERIFY_ONLY_TESTING`, `MAESTRO_FLOWS`, `SERVER_CMD`); warnings go to stderr.

| ID | Diff | Expected |
|----|------|----------|
| A1 | only `Features/Jobs/JobsScreen.swift` | ONLY_TESTING = Jobs* classes + JobDetailLatencyTests (sorted, comma), not FULL; flows = TC-EXT-* only, no TC-CAM |
| B1 | `Core/Network/X.swift` | ONLY_TESTING=FULL; flows = every p0 flow (no p1) |
| B2 | `mobile/iosApp/iosApp.xcodeproj/project.pbxproj` | FULL |
| B3 | `scripts/ios-verify.sh`, `AppFeatureRoot.swift` | FULL |
| B4 | Core + Jobs together | FULL (shared absorbs the area) |
| C1 | `iosAppTests/Features/JobDetailLatencyTests.swift` | exactly that class, no flows |
| C2 | helper `iosAppTests/Features/JobsFixtures.swift` (not a `*Tests` class) | the owning area's classes, not FULL |
| D1 | `tools/random.txt` (matches nothing) | FULL + stderr `unmapped: tools/random.txt` |
| E1 | only `docs/…` and `plans/…` | ONLY_TESTING=NONE, no flows, no server cmd, exit 0 |
| E2 | docs + Jobs source | Jobs selection only (ignored paths never widen) |
| F1 | `web/services/pose-extract-server/src/routes/x.ts` | SERVER_CMD has `npx vitest related` + `src/routes/x.ts`; iOS NONE |
| F2 | server `package.json` | SERVER_CMD is a full `npx vitest run` |
| G1 | `--pre-merge` with a Jobs diff | flows = Jobs flows + every p0 flow (adds TC-CAM-001, TC-EXT-003) |
| G2 | no `--pre-merge`, same diff | TC-CAM-001 absent |
| G3 | `--pre-merge` with docs only | still NONE |
| H1 | bad base ref | exit != 0, stderr names the ref |
| H2 | unknown option | exit 2 |
| I1 | source file with spaces in the name | area still selected, no crash |
| I2 | deleted source file | its area selected |
| I3 | deleted test file | class not in selection (cannot run); other classes unaffected |
| I4 | rename Jobs→Camera folder | both areas selected |
| J1 | uncommitted edit, no `--worktree` | NONE |
| J2 | uncommitted + untracked, with `--worktree` | both counted |
| K1 | `--json` | valid JSON with the same three values |
| L1 | base == HEAD | NONE |

Real-map integrity (`docs/qa/test-impact-map.yaml` vs the real tree):
- M1 every `tests:` entry resolves to ≥1 real `*Tests` class under `iosAppTests`; no pattern is dead
- M2 every `flows:` entry resolves to ≥1 file in `maestro/flows`
- M3 every `source:` glob matches ≥1 real file
- M4 every real file under `mobile/iosApp/iosApp/` is classified (shared / ignore / an area) so `unmapped:` stays rare

Integration (no sim): N1 `IOS_VERIFY_AFFECTED_BASE=<bad>` makes `ios-verify.sh --check-env` fail fast; N2 with the variable unset the
selection code path is untouched (diff review + `--check-env` output identical to before).

N1 safety: `xcodebuild`, `xcrun`, `maestro` and `simctl` are replaced on PATH by stubs that record a call and exit 99; the test asserts
the stubs were never called, so it can only pass if the failure happens before any build or simulator work. `ios-verify.sh --check-env`
is the entry point; the variable must be resolved before slot/simulator logic.
