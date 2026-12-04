# QA test cases — native iOS app

Columns: ID, priority, preconditions, steps, expected, automation. Automation is `automated: <flow file>` (one flow per case under `mobile/iosApp/maestro/flows/`, file name starts with the case ID), `manual`, or `pending: <reason>`. `mobile/iosApp/maestro/check-traceability.sh` enforces the mapping.

Scope is realistic user flows and common edge cases. Rare timing races are out of scope (unit tests own them).

Remote-config switches change what a run sees: `account_feature` (Saved/Account rows), `paywall_enabled` (capture gating). Each case states which state it needs. The Simulator has no camera: capture itself is manual or device-only.

Purchase E2E blockers: [purchase-e2e-blockers](../purchase-e2e-blockers.md).

Files: [browse-search](browse-search.md) · [pose-detail](pose-detail.md) · [camera-guide](camera-guide.md) · [capture-gallery](capture-gallery.md) · [saved-bookmarks](saved-bookmarks.md) · [account](account.md) · [paywall-purchase](paywall-purchase.md) · [settings](settings.md). Run instructions: [maestro README](../../../mobile/iosApp/maestro/README.md).

## Choosing tests from a diff

`scripts/affected-tests.sh <base-ref> [--worktree] [--pre-merge] [--json]` reads `git diff <base-ref>...HEAD` and the hand-kept [test-impact-map](../test-impact-map.yaml), then prints `IOS_VERIFY_ONLY_TESTING` (unit classes, `FULL` for shared code or any unmapped file, `NONE` for docs-only), `MAESTRO_FLOWS` and `SERVER_CMD` (`npx vitest related`). `IOS_VERIFY_AFFECTED_BASE=<ref> scripts/ios-verify.sh` applies the unit selection; `mobile/iosApp/maestro/run.sh <udid> $MAESTRO_FLOWS` runs the flows. Use `--pre-merge` to add every p0 flow before a merge, and run the full suite once before release. A new source file or test class that the script reports as `unmapped:` needs a line in the map; `python3 -I -m unittest discover -s scripts/tests` checks the map against the real tree.
