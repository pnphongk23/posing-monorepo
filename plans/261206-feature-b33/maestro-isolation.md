# Maestro run isolation: shared run `2026-12-06_173542` (AP-013 pre-merge)

Source: `~/.maestro/tests/2026-12-06_173542` (47 flows, 10 failed, flows from before the triage merge). Order is alphabetical by file name (flow end times from the result file mtimes, 17:36 → 17:53). Failure reasons come from each flow's failed command message and the failure screenshot; no env or command payloads were read out.

## Verdict

No failure in this run is explained by state leaking from the previous flow. All 47 flows ran from a clean launch (`clearState` + `clearKeychain`; guard in `check-traceability.sh`). Every failure has a cause of its own, and each one failed the same way on its own clean start.

| Failed flow | Ran right after | Failed step | Cause | Leak? |
|---|---|---|---|---|
| CAM-014 | CAM-011 (pass) | `camera.guideToggle` not visible, command 2 | stale: eye redesigned (already fixed in triage); excluded as asked | no |
| CAM-015 | CAM-014 (fail) | `camera.tools.poseGuide` visible | stale: id is in `CameraToolsPopover.retiredIdentifiers`; guide controls moved to the guide-adjust sheet | no |
| CAM-016 | CAM-015 (fail) | `camera.zoom.1x` visible; screenshot shows the pills still render as 1x / 2x labels, ids are `camera.zoom.lens.*` | stale: `1x`/`2x` ids are in `CameraZoomScale.retiredIdentifiers` | no |
| CAM-032 | CAM-027 (pass) | `camera.tools.mirror` visible | stale: id retired the same way as CAM-015 | no |
| PAY-001 | OFF-002 (pass) | `paywall.cta` "Continue" visible | paywall shows "Couldn't load plans" (screenshot): the build under test has no working RevenueCat key; PAY-002/022 pass because they never need plans | no (environment) |
| PAY-024 | PAY-022 (pass) | "Test valid purchase" sheet (first command) | same: no plans, so no purchase sheet (screenshot identical to PAY-001) | no (environment) |
| PAY-026 | PAY-024 (fail) | `paywall.cta` visible | same; passed 2/2 on a quiet host with a keyed build (triage) | no (environment) |
| SAV-001 | PAY-026 (fail) | `poses.header.saved` not found | stale: id no longer exists; flow is rewritten in AP-014 | no |
| SAV-002 | SAV-001 | first command, `assertTrue` on `E2E_EMAIL`/`E2E_PASSWORD` | flow needs the QA account but is tagged `[TC-SAV-002, p1]` without `e2e`, so `run.sh` does not filter it out when credentials are unset | no (tag bug) |
| SAV-003 | SAV-002 | first command, same `assertTrue` | same untagged login flow | no (tag bug) |

SAV-001/002/003 ended within 1 s of each other (17:52:08 / :09 / :09): the two login flows fail at their first command, so the timing is the `assertTrue`, not a hung device.

## Steps that change simulator-level state

Searched `flows/` and `subflows/` for `simctl`, airplane mode, location, orientation, `addMedia`, `runScript`, `permissions:`.

- `permissions:` on `launchApp` (CAM-006/018/024/040, EXT-003/010, SET-006/012, PAY-006/030 and the launch subflows): sets or denies camera/photos per launch. The next flow's own launch re-sets it, and each of those launch subflows sets camera and photos to allow, so a deny does not carry into the next flow. Not implicated here: the flow before every failure either ran with allow or is itself a failure.
- `simctl ui … appearance dark` / `content_size`: only comments in SAV-013 and PAY-017 describing a manual setup. No flow runs them. If someone applied them by hand for the ax3 flows and did not reset, appearance and text size persist for every later flow (SET-001/006/007 ran after them in this run and passed).
- `simctl addmedia`: referenced in `ext-open-add-pose.yaml` only, a Photos-library change that survives `clearState`. Login (`e2e`) flows, not part of this run.
- Nothing toggles airplane mode, location or orientation.

## Conclusion and follow-up

The hypothesis "flows leak state into each other" is not supported by this run: 3 stale ids (CAM-015/016/032), 2 stale flows (CAM-014, SAV-001), 3 PAY flows failing on the build's missing RevenueCat key, 2 login flows missing the `e2e` tag. Open items:

1. CAM-015/016/032: rewrite against the new ids (`camera.zoom.lens.*`, guide-adjust sheet) like triage did for CAM-014. Not done here.
2. SAV-002/003: add the `e2e` tag (SAV-001 is AP-014's).
3. PAY: build the run with the RevenueCat key (`Secrets.local.xcconfig` present at build time); a pre-run check that the paywall loads plans would turn this into one clear failure instead of three.
4. The result of AP-013's own run on the new main will show whether any real leak remains.

## Follow-up done (same branch)

- CAM-016: pills addressed as `camera.zoom.lens.<preset>` (CameraZoom.swift:484, id at CameraZoom.swift:41).
- CAM-015: popover has Flash/Grid/Timer/Ratio (CameraToolsPopover.swift:35 `rows`, ids `camera.tools.<row>`); the guide controls moved out, so the flow now asserts they are absent there.
- CAM-032: Mirror is the guide-adjust button `camera.guideAdjust.flip` (CameraGuideAdjust.swift:293, label "Mirror guide", value Mirrored/Normal at :292), reached through the eye `camera.guideToggle`.
- SAV-002/003 tagged `e2e`; `check-traceability.sh` fails any flow using E2E_* (own steps or a subflow) without the tag. CAM-033 only mentions E2E_EMAIL in a comment and is not a login flow.
- `run.sh` stops (exit 4) when a TC-PAY-* flow is selected and `REVENUECAT_PUBLIC_SDK_KEY` is missing/empty in `Config/Secrets.local.xcconfig` (presence only; `SECRETS_FILE` overrides the path for tests).
- SAV-013/PAY-017: headers state the manual simulator setup and that the suite neither applies nor resets it.
- Not run on a simulator yet; flows run when a slot is granted.
