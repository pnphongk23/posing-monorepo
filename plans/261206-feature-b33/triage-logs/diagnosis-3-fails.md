# Diagnosis of the 3 failing flows (static, no sim)

| Flow | Verdict | Evidence |
|---|---|---|
| TC-EXT-001 | Stale flow, fixed | Failure screenshot (`~/.maestro/tests/2026-12-06_162739`) shows the Add pose form with "Cancel" top right and no Back. `AddPoseScreen.swift:532` `Button("Cancel") { dismiss() }`, id `addPose.cancelButton` (:538). Flow line 66 tapped "Back". Now taps `addPose.cancelButton`. |
| TC-EXT-005 | Stale flow, fixed | `AddPoseScreen.swift:204-207`: `submitHint` is nil once a photo is selected; `ext-open-add-pose` has already picked one. The flow waited for `addPose.submitHint` after the pick. The hint (no photo) is covered by TC-EXT-008 (passed). Flow now asserts the hint is NOT visible after the pick. |
| TC-PAY-026 | NOT diagnosed, not shown to be a flow problem | Log: `paywall.cta`, `plan.annual`, tap on `plan.monthly` all passed in `pay-buy-monthly`; next `tapOn paywall.cta` failed, and the failure screenshot is the iOS home screen (app not in foreground). No `posing-*.ips` crash report after 15:20 (run was 16:21). `paywall.cta` id exists (`PaywallScreen.swift:19`). Two candidates: the app left the foreground with no crash report, or the run was disturbed because another Maestro run (AP-014, sim CF871F97) was alive on this host at that time (Maestro driver port 7001 is host-global, `ios-verify.sh` R4). PAY-024 (same subflow) passed. Needs a rerun on a quiet host before calling it an app bug. |

The two edited flows are unverified until rerun on the sim (EXT-001, EXT-005).

## "E2E_EMAIL is unset" lines in the GREEN logs are not a warning
`subflows/pay-sign-in.yaml:7-12` are `assertTrue` steps whose `label` is that text; Maestro prints the label for
every run and the status after it. In `triage-PAY-023/025/030` the status is `COMPLETED`, so the condition
`E2E_EMAIL != null && length > 0` held: the variables were set. The sign-in steps that follow (email entry,
`signin.password`, `signin.submit`) also completed. A missing variable would show `FAILED` on that line and stop
the flow. `triage-PAY-030` also prints "E2E_EMAIL_B / E2E_PASSWORD_B missing ... COMPLETED" (TC-PAY-030 lines 8-10): same label mechanism, so the B pair was set too. Not a false green.

Update: TC-PAY-026 passed 2/2 on a quiet host (rerun logs in this folder). The first failure is classed as host interference, not an app or flow defect.
