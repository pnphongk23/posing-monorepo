# QA test cases — native iOS app

Columns: ID, priority, preconditions, steps, expected, automation. Automation is `automated: <flow file>` (one flow per case under `mobile/iosApp/maestro/flows/`, file name starts with the case ID), `manual`, or `pending: <reason>`. `mobile/iosApp/maestro/check-traceability.sh` enforces the mapping.

Scope is realistic user flows and common edge cases. Rare timing races are out of scope (unit tests own them).

Remote-config switches change what a run sees: `account_feature` (Saved/Account rows), `paywall_enabled` (capture gating). Each case states which state it needs. The Simulator has no camera: capture itself is manual or device-only.

Purchase E2E blockers: [purchase-e2e-blockers](../purchase-e2e-blockers.md).

Files: [browse-search](browse-search.md) · [pose-detail](pose-detail.md) · [camera-guide](camera-guide.md) · [capture-gallery](capture-gallery.md) · [saved-bookmarks](saved-bookmarks.md) · [account](account.md) · [paywall-purchase](paywall-purchase.md) · [settings](settings.md) · [navigation](navigation.md) · [offline-poses](offline-poses.md). Run instructions: [maestro README](../../../mobile/iosApp/maestro/README.md).

## Choosing tests from a diff

`scripts/affected-tests.sh <base-ref> [--worktree] [--pre-merge] [--json]` reads `git diff <base-ref>...HEAD` (plus uncommitted and untracked files with `--worktree`) and the hand-kept [test-impact-map](../test-impact-map.yaml), then prints:

- `IOS_VERIFY_ONLY_TESTING`: unit classes, `FULL` (shared code, a Swift file with no findable dependents, or any unmapped file) or `NONE` (docs/plans only);
- `MAESTRO_FLOWS`: flow files (repo-relative); an empty value means none, so do not pass it to `run.sh` blank, which runs every flow;
- `SERVER_CMD`: `npx vitest related` for changed server source, a full `vitest run` for server config;
- `SCRIPT_TESTS`: set when the selector, its tests or the map changed; run `python3 -I -m unittest discover -s scripts/tests`.

`IOS_VERIFY_AFFECTED_BASE=<ref> scripts/ios-verify.sh` applies the unit selection (committed range plus uncommitted edits); `mobile/iosApp/maestro/run.sh <udid> $MAESTRO_FLOWS` runs the flows.

**Before merging to main use `--pre-merge`**: it forces `IOS_VERIFY_ONLY_TESTING=FULL` (the full unit suite) and adds every p0 flow to the affected ones. Docs-only diffs stay `NONE`.

How dependents are found, and where it can miss or over-select:
- A changed Swift file selects every XCTestCase class declared in the test files its area lists, plus the test files that mention a name it declares, extends or defines at top level (types, `func`, `let`, `var`, 4+ characters). Source files that mention it add their area's **unit tests only**. This is **one hop**: a test that only reaches the changed code through an intermediate source file is not found, which is why `--pre-merge` runs everything.
- Maestro flows follow the changed file's own area (and `runFlow` chains), never type references; a flow in another area that uses the changed code is covered by `--pre-merge` (p0) only.
- Matching is by name (comments excluded), so a generic name selects more than needed. Over-selection is accepted; missing a test is not.
- FULL when a changed file is shared (Core, DesignSystem, root view, project settings, `ios-verify.sh`), declares no eligible type, declares a type name under 4 characters, or has a non-private `extension` of a type that is not declared in the repo (`extension URL`). FULL still lists the affected flows plus every p0 flow. `private extension` of a system type is file-scoped and does not force FULL. Shared files that merely mention a changed type are not followed.
- `project.pbxproj`: if the only changed lines register `.swift` files (build file, file reference, group child, Sources phase), those files are analysed as changed; any other change (build settings, targets, other phases, resources) or an unreadable diff is FULL.
- Changing a flow runs that flow; changing a subflow runs every flow that reaches it through `runFlow` plus every p0 flow; `run.sh`/config run p0.

A new source file or test class that the script reports as `unmapped:` or that `test_m5` rejects needs a line in the map. `python3 -I -m unittest discover -s scripts/tests` checks the map against the real tree.
