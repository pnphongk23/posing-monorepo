# Maestro E2E suite (iOS, Dev scheme)

Bundle id `posing.camera.app` (passed once as `APP_ID` by `run.sh`). Flows are P0 smoke; cases and IDs live in [docs/qa/test-cases](../../../docs/qa/test-cases/README.md).

Flow files must be named `<CASE-ID>-<slug>.yaml` with first line `# <CASE-ID> <title>`; the check enforces both.

## Run
1. Pick a simulator that is yours for the run (the lane uses `ai-pose-test`, coordinate the slot with the Feature lane). Never use a personal device-named sim.
2. Install the Dev build right before the run: `xcrun simctl install <UDID> <derived-data>/Build/Products/Debug-Dev-iphonesimulator/posing.app` (build: `xcodebuild -workspace mobile/iosApp/iosApp.xcworkspace -scheme Dev -destination 'id=<UDID>' -derivedDataPath /tmp/dd-shared build`; one build at a time, keep >1.5 GB disk free).
3. `mobile/iosApp/maestro/run.sh <UDID> [flow-file]` — checks traceability, then runs every flow (or the given one). Each flow starts with `subflows/launch.yaml` (clean state), so order does not matter.

Run Maestro with the working directory **outside the repo** unless `SHOTS_DIR` is set (run.sh then writes one
PNG per flow into that directory): a `takeScreenshot` with a bare name lands in the current directory, which is
how 19 run screenshots ended up inside `maestro/` and had to be moved out.

### Requirements for the guards (`run.sh` runs them first)
`check-traceability.sh` calls `check-flow-isolation.py`, which needs **python3 with PyYAML**. Install it with
`python3 -m pip install pyyaml`; check with `python3 -I -c 'import yaml'`. Without it the guard prints
`check-flow-isolation: PyYAML is required (python3 -m pip install pyyaml)`, exits 1, and `run.sh` stops before any
flow runs (a missing dependency never reads as a pass). Note that `/usr/bin/python3` (Xcode's) has no PyYAML; use the
python3 first on PATH that has it. `check-flow-isolation-selftest.sh` (fixtures, no simulator) runs inside the
traceability check; `run-selftest.sh` (stub maestro/simctl) is run by hand after changing `run.sh`.

### Tags that keep a flow out of a run
`e2e` needs `E2E_EMAIL` (skipped without it); `stale` never runs; `manual-ax` (with `ax3` or `ax5`) needs the
simulator set to dark mode and that text size by hand, and runs only as `RUN_MANUAL_AX=1 run.sh <UDID> <one flow>`
once `run.sh` reads that state back from `simctl ui` (a different size, or two sizes in one run, exits 5 / 6).

Flows need network (server catalogue). Saved/Account cases stay pending until `account_feature` is on in the server config.

## Selectors
Prefer accessibility ids (`poses.first-card`, `search.field`, `gallery.empty.openCamera`, ...) and stable accessibility labels ("Open Camera", "Capture photo", "Open Settings").

## Identifier requests (ledger: QA-261029-ID)
Landed in f8a49cc and used by the flows: `poseDetail.use`, `poseDetail.back`, `dock.camera`, `camera.shutter`, `gallery.empty.openCameraButton`, `dock.account` (subflow `open-settings`), `poses.more` → `poses.menu.jobs` / `poses.menu.saved`, `about.close`.

Tabs: `dock.create`, `dock.account`, `dock.library` (segments `library.segment.saved|created|shots`), `dock.explore`, `dock.camera`. Create is the launch tab only with extraction on; the default (flag off) launch lands on Explore, whose title is "Explore" and which still owns `poses.*`. Gallery now lives under Library → Shots (no Gallery title row or Add pose there).

Still requested (flows keep a `TODO(QA-261029-ID)` text selector): `settings.privacy.section`, `settings.replayOnboarding`, `settings.about`; paywall CTA, close and sign-in prompt; the camera guide overlay (or its toggle) so TC-CAM-001 can prove the guide is drawn; a capture seam on the simulator (fixture image) for TC-GAL-002 and TC-PAY-001.

## Lane notes (hard-won, keep short)

- **One Maestro run at a time per host.** The iOS driver listens on `127.0.0.1:7001`, which is host-global: a
  second concurrent run fails with `Failed to connect to /127.0.0.1:7001`. Restart the simulator between groups.
- **`clearState` 405 / "no relaunch" after a launch is an environment class, not a product bug** — retry once
  after restarting the sim; never assert past it.
- **Regex ids must be single-quoted** (`'saved\.unsave\..*'`); double quotes eat the backslashes.
- **`runFlow` has no `env:`** — pass values with `-e KEY=value` on the Maestro invocation.
- **A run with no COMPLETED line for a step, a crash, or a cap/hang is BLOCKED, never PASS.**
- Traceability: 1 case = 1 flow, `tags: [TC-ID, ...]` with the TC id first, docs row `automated: <file>`;
  `check-traceability.sh` enforces all of it.
- Saved ids worth knowing: `saved.unsave.<poseID>`, `saved.snackbar`, `saved.snackbar.undo`; the snackbar lives
  ~4 s, so the Undo tap must be the command right after it appears.

## Traceability (case → flow → status)

| Case | Pri | Flow / status |
|---|---|---|
| TC-ACC-001 | P1 | automated — `flows/TC-ACC-001-account-signed-out.yaml` |
| TC-ACC-002 | P1 | pending (needs test credentials) |
| TC-ACC-003 | P1 | pending |
| TC-ACC-004 | P1 | pending |
| TC-ACC-005 | P1 | pending (server delete landing) |
| TC-ACC-006 | P1 | manual |
| TC-ACC-007 | P1 | automated — `flows/TC-ACC-007-email-form.yaml` |
| TC-ACC-008 | P1 | automated — `flows/TC-ACC-008-accounts-off.yaml` |
| TC-ACC-009 | P1 | automated — `flows/TC-ACC-009-apple-button-label.yaml` |
| TC-ACC-010 | P1 | automated — `flows/TC-ACC-010-fresh-install-copy.yaml` |
| TC-BRW-001 | P0 | automated — `flows/TC-BRW-001-launch-catalogue.yaml` |
| TC-BRW-002 | P1 | manual |
| TC-BRW-003 | P1 | manual |
| TC-BRW-004 | P0 | automated — `flows/TC-BRW-004-search-empty.yaml` |
| TC-BRW-005 | P1 | manual |
| TC-BRW-006 | P1 | manual |
| TC-BRW-007 | P1 | manual |
| TC-BRW-008 | P2 | manual |
| TC-CAM-001 | P0 | automated — `flows/TC-CAM-001-use-pose-opens-camera.yaml` |
| TC-CAM-002 | P1 | manual (device; sim cannot pinch reliably) |
| TC-CAM-003 | P1 | manual |
| TC-CAM-004 | P0 | automated — `flows/TC-CAM-004-grid-and-picker.yaml` |
| TC-CAM-005 | P1 | manual |
| TC-CAM-006 | P1 | manual |
| TC-CAM-007 | P1 | automated — `flows/TC-CAM-007-last-pose-after-relaunch.yaml` |
| TC-CAM-011 | P1 | automated — `flows/TC-CAM-011-explicit-pose-beats-remembered.yaml` |
| TC-CAM-008 | P2 | manual |
| TC-CAM-009 | P0 | automated — `flows/TC-CAM-009-camera-from-home-closes-to-home.yaml` |
| TC-CAM-010 | P1 | manual |
| TC-GAL-001 | P0 | automated — `flows/TC-GAL-001-empty-gallery.yaml` |
| TC-GAL-002 | P0 | manual (device) |
| TC-GAL-003 | P1 | manual |
| TC-GAL-004 | P1 | manual |
| TC-GAL-005 | P1 | manual |
| TC-GAL-006 | P1 | manual |
| TC-GAL-007 | P1 | manual |
| TC-PAY-001 | P0 | automated — `flows/TC-PAY-001-capture-gated.yaml` |
| TC-PAY-002 | P0 | automated — `flows/TC-PAY-002-capture-ungated.yaml` |
| TC-PAY-003 | P1 | automated — `flows/TC-PAY-003-paywall-signin-prompt.yaml` |
| TC-PAY-004 | P1 | pending (queued E2E, after M01 closes) |
| TC-PAY-005 | P1 | pending (queued E2E) |
| TC-PAY-006 | P1 | pending (queued E2E) |
| TC-PAY-007 | P1 | manual |
| TC-PAY-008 | P1 | automated — `flows/TC-PAY-008-close-paywall.yaml` |
| TC-DET-001 | P0 | automated — `flows/TC-DET-001-open-detail.yaml` |
| TC-DET-002 | P1 | manual |
| TC-DET-003 | P1 | manual |
| TC-DET-005 | P1 | pending (needs signed-in seam) |
| TC-DET-006 | P1 | manual |
| TC-DET-007 | P0 | automated — `flows/TC-DET-007-camera-back-returns-to-detail.yaml` |
| TC-DET-008 | P0 | automated — `flows/TC-DET-008-try-pose-visible-without-scroll.yaml` |
| TC-DET-009 | P1 | manual |
| TC-SAV-001 | P0 | automated — `flows/TC-SAV-001-saved-signed-out.yaml` |
| TC-SAV-002 | P1 | pending |
| TC-SAV-003 | P1 | pending |
| TC-SAV-004 | P1 | pending |
| TC-SAV-005 | P1 | pending |
| TC-SAV-006 | P1 | manual |
| TC-SAV-007 | P1 | pending |
| TC-SAV-017 | P0 | automated — `flows/TC-SAV-017-guest-save-unsave.yaml` |
| TC-SAV-018 | P0 | automated — `flows/TC-SAV-018-guest-save-accounts-off.yaml` |
| TC-SAV-019 | P0 | automated — `flows/TC-SAV-019-signin-merges-guest.yaml` (needs `E2E_EMAIL`) |
| TC-SAV-023 | P0 | automated — `flows/TC-SAV-023-signout-hides-account-saved.yaml` (needs `E2E_EMAIL`) |
| TC-SAV-030 | P0 | automated — `flows/TC-SAV-030-guest-camera-picker-saved.yaml` |
| TC-SAV-031 | P1 | automated — `flows/TC-SAV-031-saved-detail-back-keeps-list.yaml` |
| TC-SAV-032 | P1 | unit |
| TC-SAV-033 | P1 | automated — `flows/TC-SAV-033-saved-detail-back-then-leave.yaml` |
| TC-SAV-034 | P1 | automated — `flows/TC-SAV-034-unsave-from-detail-then-back.yaml` |
| TC-SAV-041 | P0 | unit — `PosesAdapterTests`; end to end through TC-SAV-019 |
| TC-SAV-042 | P0 | automated — `flows/TC-SAV-042-saved-last-unsave-then-leave.yaml` (needs `E2E_EMAIL`) |
| TC-SET-001 | P0 | automated — `flows/TC-SET-001-settings-about.yaml` |
| TC-SET-002 | P1 | manual |
| TC-SET-003 | P1 | manual |
| TC-SET-004 | P2 | manual |

Regenerate when a case changes; `check-traceability.sh` fails if an `automated:` case and its flow disagree.
