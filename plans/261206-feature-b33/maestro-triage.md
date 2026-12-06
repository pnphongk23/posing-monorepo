# Maestro triage for build 33 (12 failing flows)

Source of failures: `ap015/pre-merge.log`. Step A is static (no sim run); flows below marked "edited" are
unverified until they run on the sim.

| Flow | Class | Evidence | Action |
|---|---|---|---|
| TC-PAY-001/023/024/025/026/030 | (b) environment | `PaywallModel.ctaTitle` is "Continue" only once plans load; the CTA was visible but not "Continue", and 024 never saw the Test Store dialog, so the offering never loaded. Debug-Dev gets the RevenueCat Test Store key only from gitignored `mobile/iosApp/Config/Secrets.local.xcconfig` (`Dev-Debug.xcconfig` `#include?`; `docs/qa/purchase-e2e-blockers.md` row 1). The `ai-pose-feat33` worktree had no such file, so the app was built with the placeholder key. | Copied the file from the main checkout (gitignored, not committed). **Needs a rebuild**: the key is baked in at build time. No flow change. |
| TC-CAM-014 | (a) stale | The eye (`camera.guideToggle`, label "Adjust guide") is now always present, dimmed and disabled with no pose, and opens the guide settings sheet (`camera.guideAdjust`) instead of toggling "Hide/Show pose guide" (`CameraFeature.swift` ~1452, added in `84a8b1db`). | Edited the flow and the TC row: disabled before a pose, enabled after, tap opens `camera.guideAdjust` (`showGuide` row present), Done closes it. |
| TC-EXT-001/005/008 | (a) stale | The Add pose screen presents the system picker on appear when no photo is set (`AddPoseScreen.swift` onAppear). `addPose.photoPicker` is hidden behind the sheet, so the old "wait for the id, tap it" step times out. The entry is now Create → Choose photo. | New subflow `ext-open-add-pose.yaml` (Create → Choose photo → pick → "Change photo", with the retry); `ext-add-pose-form` uses it. 001 returns to Explore before opening Jobs. 005 starts from the picked photo. 008 cancels the auto-opened picker, asserts the hint, taps the CTA (picker opens again), cancels. Intent unchanged, so TC rows are unchanged. |
| TC-GAL-022 | (a) stale | Same cause: the form only shows after a photo is picked. | Uses `ext-open-add-pose`, then asserts `addPose.photoPicker` + `addPose.title` and no sign-in prompt. |
| TC-SAV-001 | (a) stale, **not rewritten** (AP-014) | `poses.header.saved` no longer exists in app code. Saved is now a Library tab segment (`f1098013`) and a Settings row (`settings.saved.row`). The signed-out panel id `saved.signIn` still exists (`APSavedList.swift`). | Rewrite after AP-014 settles where signed-out Saved lives. |

No (c) findings: no flow shows an app bug.

## Root cause
Build 32 ran only the 25 flows picked by the affected-tests selection, not the whole suite. The Create tab,
the auto-opened picker, the camera eye and the Saved move changed UI that 12 other flows still drove, and none
of those 12 were in the selection, so the stale flows reached build 33 unseen. The per-flow causes are in the table.

## Rule from now on
A TestFlight build must run **every** Maestro flow, not a selection. Selection by affected files stays fine for
branch gates; the release gate is the full suite.

## TDD record
`ap015/pre-merge.log` is the RED for each of the 12 flows (failure lines at the top of this table).
After the fixes and the rebuild, each flow is rerun on the same build and its result is appended below as GREEN.

### GREEN results
Build: branch `test/maestro-triage-b33` rebuilt incremental on `/tmp/dd-shared` with the real `Secrets.local.xcconfig`, sim 7CC9393C, e2e creds loaded. Logs: `triage-logs/` (Maestro stdout; screenshots stay in `~/.maestro/tests/`).
Run stopped after EXT-008 because slot 1 was handed back to AP-013.

| Flow | Result |
|---|---|
| TC-PAY-001 | GREEN |
| TC-PAY-024 | GREEN |
| TC-PAY-026 | GREEN on rerun (2/2, guest, no E2E env, build d605a5a5 + same flows, Maestro lock held, nothing in parallel). The first FAIL (home screen, `paywall.cta` gone) did not reproduce on a quiet host: most likely disturbed by the parallel Maestro run of another lane. Logs `triage-PAY-026-rerun1/2.log` |
| TC-PAY-023 | GREEN |
| TC-PAY-025 | GREEN |
| TC-PAY-030 | GREEN |
| TC-CAM-014 | GREEN |
| TC-EXT-001 | FAIL: tap "Back" not found at the end (flow step I could not check statically); not yet fixed |
| TC-EXT-005 | FAIL: `addPose.submitHint` not visible after picking a photo; not yet diagnosed |
| TC-EXT-008 | GREEN |
| TC-GAL-022 | NOT RUN (slot handed back) |

## Step B plan
- Needs a rebuild of the current branch (the key change only takes effect in a new build). Existing `/tmp/dd-shared` was built without the key.
- Run order: PAY-001 first (cheapest proof the key fixes it), then PAY-024/026, then 023/025/030 (e2e creds), then CAM-014 and EXT-001/005/008, GAL-022.
- If any edited flow fails at a step I could not check statically (picker labels, `enabled:` matching on the eye, `camera.guideAdjust.*` ids), fix and rerun that flow only.
