# Slot run on build aec5c509 (sim 7CC9393C, Debug-Dev, real Secrets key)

| Flow | Result | Note |
|---|---|---|
| TC-CAM-014 | FAIL → PASS | showGuide tap hit the row centre; fixed with `point: "90%,50%"` (b584af1f), not an app regression |
| TC-SAV-001 | FAIL | stale flow, rewritten later; recorded only |
| TC-CAM-015 / 016 / 032 | PASS | rewritten flows |
| TC-PAY-002 | PASS | RevenueCat key pre-check passed |
| TC-EXT-001 | FAIL → PASS | free QA account hit the Premium gate before consent (flow assumed no gate) and Jobs moved to Library > Created; paywall switched off by debug launch arg, TC precondition updated (6da92d2a) |
| TC-EXT-005 / 008 / 010 | PASS | |
| TC-PAY-023 / 025 / 030 | PASS | |
| TC-GAL-022, TC-SET-005 | PASS | |

Real `--exclude-tags` (folder with SAV-013, PAY-017, CAM-016): only CAM-016 ran, both manual-ax flows skipped (`exclude-tags-real.log`).
Real `xcrun simctl ui`: `appearance` → `light`, `content_size` → `large`; `RUN_MANUAL_AX=1` on SAV-013 exits 5 with the mismatch message (`manual-ax-real.log`).
