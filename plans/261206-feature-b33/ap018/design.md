# AP-018 design: Explore detail shows the account's saved state

Cause: community rows are mapped with `isSaved=false` (PoseServiceAdapter), and `PosesViewModel.savedState` reads
overrides → list row → `pose.isSaved`. A signed-in account has no layer that knows its saved ids on the community
route; a guest has one (`markingGuestSaves`).

Design (server and flags unchanged):
1. **Source**: `GET /api/me/saved`, paged at limit 100 until `total` is covered, but at most 10 pages (1000 ids): beyond the cap, or on a page with 0 rows, the read stops and keeps what it has, through the existing remote
   (`PoseAPIServiceAdapter.savedPoseIDs()` → `Set<String>`). Offline / failure: ids of the cached Saved catalog rows
   when there are any (AP-013), otherwise throw — an unknown answer is never an empty set. No session: empty, and no call.
2. **Storage**: `PosesViewModel.accountSavedIDs: Set<String>?` (`nil` = unknown). Not written into list rows, so Explore
   keeps no badge. `savedState` order: confirmed override → account ids contain the id → list row → `pose.isSaved`.
3. **Lifecycle**: read once per session by `loadAccountSavedIDs()` (first Explore load / first detail), `force` on
   pull-to-refresh and on `guestSavedMerged` (so a late merge is picked up). Save / Unsave update the local copy
   (`updateSavedLocally` also edits the set), so no re-read per detail. `resetForSessionChange` sets it back to `nil`
   (SessionScope), and a read that started under the previous ticket is discarded.
4. **Failure**: a failed read leaves `nil`, never blocks the detail; the next refresh retries.
5. **Tests**: `PoseDetailSavedStateTests` (model) and `PoseSavedIDsAdapterTests` (adapter); TC-SAV-035…036; one e2e flow.

Rules added in review: a Save / Unsave while `accountSavedIDs == nil` leaves it `nil` (a one-id set would claim every other pose is
unsaved); a read that lands after a Save / Unsave confirmed during the read loses to that confirmed override (the override stays
first in `savedState`).

Partial cache (AP-014 note): ids taken from the offline Saved catalog may be incomplete after a session change or merge. `savedState`
only ever uses the set to answer **true** for a member; an absent id falls through to the row (`false` on the community route), so
absence is never read as "confirmed not saved". When AP-014's "confirmed by the remote in this session" flag is merged, the cache
fallback of `savedPoseIDs()` is used only while that flag is set or marked as partial, with a unit case: a partial cache shows Remove
for a member and does not claim anything about the others. TC-SAV-041 belongs to AP-014; AP-018 stays on 035..040.
