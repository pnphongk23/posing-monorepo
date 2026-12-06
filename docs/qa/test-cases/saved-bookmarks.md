# Saved poses (FEAT-013, redesigned build 18)

Business behaviour of the Saved surface: what a user can keep, see, and lose. Saved is a **pushed
destination** (header with Back, no dock), reached from Settings → Library → Saved and from the Poses More
menu. It is account-scoped: the list belongs to the signed-in account and only to it.

Board source: `/tmp/ds-261030/export-c/06-board01..10.png`. Gap source: `/tmp/gap/05-06.md` §06. The board
slice landed in `1925f5c` + `6eab7c9` (undo, offline rows, board copy) — present in **1.1 (18)** but
**not** in the 1.1 (17) build `a03d03a`, where they were a regression-only pass.

Status legend: `automated:` = committed flow that passes, `draft:` = flow in
`docs/qa/redesign-drafts/saved-paywall/` (not yet run), `unit:` = XCTest only, `pending` = blocked on an id
or on data, `out of scope 1.1` = agreed out of this release.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-SAV-001 | P0 | guest (signed out), nothing saved, `account_enabled` on | 1. Launch. 2. Library › Saved | **Replaces the sign-in gate (build 33).** A guest sees the empty Saved state (`saved.browseCommunity`), not `saved.signIn`: Saved is a local list for guests, never a wall | automated: TC-SAV-001-saved-signed-out.yaml (rewritten for build 33) |
| TC-SAV-002 | P1 | signed in, pose not yet saved | 1. Open any pose. 2. Tap Save (`poseDetail.saveButton`). 3. Settings → Library → Saved | The pose is listed (`poses.first-card` for the first row): "saved" and "listed" are the same fact | automated: TC-SAV-002-saved-list-loaded.yaml |
| TC-SAV-003 | P1 | signed in; the flow seeds its own data | 1. Sign in. 2. Run `subflows/saved-seed.yaml` (saves two poses through the UI, idempotently). 3. Settings → Library → Saved. 4. Unsave every row until the list is empty. 5. Leave and re-enter Saved | The rows leave the list one `DELETE` at a time (`saved.unsave.<poseID>`, snackbar per removal), the empty state owns the screen, and **coming back keeps it empty** — the entry read is always a fresh saved collection (`/api/me/saved`, fix `62238d1`), so a removal that survived this reload is a write, not a local hide. Verified on build 22 (dev22 SAV investigation, 05:37–05:38 UTC): the unsave persists across relaunch. The flow no longer assumes any saved pose exists on the shared account — the dev22 investigation had consumed the only one, which is what starved the case before. No blocker note: the build-21 defect (`SAV-010`, wrong feed read) is fixed | automated: TC-SAV-003-unsave-removes.yaml (self-seeding; verified on 1.1 (22)) |
| TC-SAV-004 | P1 | signed in, nothing saved | 1. Settings → Library → Saved | "No saved poses yet" / "Tap Save on any pose to keep it here." and one **Browse poses** (`saved.browseCommunity`) that lands on the **Poses tab at its root** (`poses.open-search` / `poses.category.all` visible, `saved.back` gone, Settings not showing). No error styling, no count text | automated: TC-SAV-004-empty-browse.yaml |
| TC-SAV-005 | P1 | signed in, one saved pose | 1. Tap the saved pose. 2. Tap "Try this pose" (`poseDetail.use`) | The detail opens (`poseDetail.title`) and its Try action opens the camera with that pose; the row is a link, so a tap outside the unsave control never removes anything | pending-e2e |
| TC-SAV-006 | P1 | signed in, saved poses, device offline | 1. Open Saved offline (evidence run: `-AIPoseSavedOfflineFixture 2`) | `saved.offlineBanner` "You're offline. Changes will sync when you're back online." above the rows; the first rows stay usable, rows the cache cannot serve are dimmed and labelled "Not saved offline". Neither the empty state nor the failure panel appears: offline is its own state | draft: redesign-drafts/saved-paywall/flows/TC-SAV-006-offline-banner-rows.yaml + unit: offline index / presentation rules (real network loss cannot be simulated per app) |
| TC-SAV-007 | P1 | A has saved poses, B has none | 1. As A, open Saved. 2. Sign out. 3. Sign in as B. 4. Open Saved | B sees B's list only, with no flash of A's data during the switch; signing out clears the list instead of leaving it readable | pending-e2e (needs `E2E_EMAIL` and `E2E_EMAIL_B`); build 33 adds the guest leg in TC-SAV-023 / TC-SAV-024 |
| TC-SAV-008 | P1 | cold start, signed in | 1. Open Saved immediately | The skeleton (`saved.loading`) stands in for the list while the first page loads — never an empty state, never a spinner over a blank screen | unit: `SavedSurfaceStage.resolve` + `APCatalogPresentationRule.presentation` (loading precedes empty) |
| TC-SAV-009 | P1 | signed in, Saved load fails | 1. Open Saved with the account API unreachable (Debug `-AIPoseAPIBaseURL` relaunch) | `saved.retry`: "Couldn't load saved poses" + "We couldn't reach your account. Your saved poses are safe." and one **Try again** that retries in place. The empty state is never shown for a failure | draft: redesign-drafts/saved-paywall/flows/TC-SAV-009-load-error-retry.yaml |
| TC-SAV-010 | P1 | signed in, at least two saved poses | 1. Tap the first row's unsave. 2. Wait up to 15 s for the snackbar (the removal is server-confirmed before the row leaves the list). 3. Tap **Undo** | The snackbar says "Removed <pose name>" with **Undo** (bottom, above the safe area); tapping Undo puts that exact pose back **at its previous index** through the real bookmark service (`poses.first-card` reads the same title again). The flow logs the measured tap→snackbar latency as `SNACKBAR_LATENCY_MS`, so a slow server appears in the evidence instead of being read as a missing bar. Without the restore the destructive tap would be unrecoverable in a list whose entire purpose is keeping poses. The row leaves **only when the server confirms**, so a flow must wait longer than 4 s (the bar's own dismiss delay) before asserting the row is gone, and must not read the still-present row as "nothing happened": while the request is out the tile is the muted busy one (see TC-SAV-016) | automated: TC-SAV-010-unsave-undo.yaml |
| TC-SAV-011 | P1 | signed in, a saved pose with a long name | 1. Open Saved | Titles wrap to at most three lines without pushing the unsave control out of its 44 pt target and without overlapping the thumbnail | pending-e2e (needs long-name data) |
| TC-SAV-012 | P1 | accounts on | 1. Settings → Library → Saved (`settings.saved.row`). 2. Tap Back (`saved.back`) | Returns to Settings — not Poses, not out of the app: Saved is pushed from where it was opened | automated: TC-SAV-012-back-to-settings.yaml |
| TC-SAV-013 | P2 | signed in or out, dark + AX3 | 1. Open Saved at accessibility text size in dark mode | Rows, gate and state panels stay usable: titles wrap, the unsave control keeps at least its 44 pt target, the panel's action stays full-width | automated: TC-SAV-013-ax3-dark.yaml |
| TC-SAV-014 | P1 | signed in, device offline | 1. Open Saved offline (`-AIPoseSavedOfflineFixture 0`, so no row is cached) | No row offers **Remove from saved**, and the reason is stated on screen (banner + "Not saved offline"). Offering the destructive action offline would either fail silently or look successful while the server never heard it | draft: redesign-drafts/saved-paywall/flows/TC-SAV-014-no-unsave-offline.yaml |
| TC-SAV-015 | P1 | signed in, at least two saved poses | 1. Unsave a row. 2. Tap **Undo** while the restore cannot reach the server | The pose is **not** added back (no optimistic ghost row in the list) and the Undo action stays available so the user can retry; a failure never leaves the list claiming a pose is saved when it is not | unit: undo-failure path (no flow: there is no seam that makes only the re-save fail; the server must stay reachable for the list itself) |
| TC-SAV-016 | P2 | signed in, saved poses, account API slow or failing | 1. Tap a row's unsave (`saved.unsave.<poseID>`). 2. Watch the tile before the server answers. 3. Let the request fail, then repeat against a fast server | While the request is out the tile is **visibly taken**: muted `controlFill` instead of the accent fill, a small spinner in place of the bookmark-slash (the same glyph in the disabled colour with Reduce Motion on), `isEnabled=false`, accessibility value "In progress", and the accessible name unchanged. A second tap in that window is ignored — visibly so, not silently. On failure the tile returns to the accent resting tile and the existing failure bar (`saved.snackbar`, action **Dismiss**) states the reason; on success the row leaves and the Undo bar behaves as before | unit: tile state rule + pending/reverted transitions (`APSavedListTests`) — no flow: the request cannot be slowed from the outside without a seam |

## Build 33: guests save locally, sign-in merges (AP-014)

Decisions: Save is free (no Premium gate). A guest saves and unsaves on the device and the row appears in
Library › Saved. For a guest, Save and the Saved segment do **not** depend on the remote `account_enabled`
flag (the flag only hides sign-in affordances). On sign-in the guest's poses are merged into the account
(`PUT /api/me/saved/:poseId`, idempotent), then the guest copy is deleted pose by pose, only after the server answers 2xx (network error / 5xx keeps the pose local and retries next time; no pose is ever lost). One exception (PM): a 404 whose body carries the saved route's `NOT_FOUND` code drops the pose; any other 404 is transient and keeps it. The server API is unchanged.
Design: `plans/261206-feature-b33/ap014/design.md`.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-SAV-017 | P0 | guest, nothing saved | 1. Open a pose. 2. Tap Save (`poseDetail.saveButton`). 3. Library › Saved | No sign-in prompt. The button reads "Remove from saved"; the pose is the row in Saved (`poses.first-card`). Tap the row's unsave control (`saved.unsave.<id>`): the row is gone from Saved and the empty state returns | automated: TC-SAV-017-guest-save-unsave.yaml + unit: guest store add/remove, `PoseSessionBookmarkService` routes a guest to the local store and never calls the API |
| TC-SAV-018 | P0 | guest, remote `account_enabled` off (`-AIPoseAccountEnabled false`) | 1. Open a pose. 2. Tap Save. 3. Library tab | The Save control is visible and works; the Library shows the Saved segment and lists the pose. No Settings account row is shown | automated: TC-SAV-018-guest-save-accounts-off.yaml + unit: `PoseDetailSaveVisibility` and `LibrarySegment.visible` ignore the account flag for Saved |
| TC-SAV-019 | P0 | guest saved poses A and B; account X already has B and C saved | 1. Sign in as X. 2. Open Library › Saved | A, B, C each listed **once** (B is not duplicated), nothing from the guest set is missing. After the merge the guest copy is empty: sign out and open Saved as a guest, the list is empty | automated: TC-SAV-019-signin-merges-guest.yaml (needs `E2E_EMAIL`) + unit: merge with overlap, guest store empty after success |
| TC-SAV-020 | P0 | guest saved A, B, C; the network fails after the 1st PUT | 1. Sign in. 2. The merge hits the failure after A. 3. Restore the network and read Saved again (or relaunch) | A is already on the account and gone from the guest copy; B and C stay in the guest copy and are PUT on the next run. End state: A, B, C on the account, guest copy empty, no pose lost, none duplicated | unit: merge stops on a transport/5xx error, keeps the unsent rows, a second run finishes (no sim: the network cannot be cut for one app) |
| TC-SAV-021 | P1 | guest saved poses A, B, C; PUT for A answers `404` with error code `NOT_FOUND` (pose no longer published); a second case answers a foreign `404` (no envelope / proxy HTML) | 1. Sign in | Only a 2xx removes a pose from the guest copy, with one exception: a `404 NOT_FOUND` from the saved route drops that pose (the account could never list it). A foreign 404 is a transient error: the pose stays local and the run stops for a retry. A `NOT_FOUND` does not block the rest | unit: NOT_FOUND drops that row and merges the rest; foreign 404 keeps it |
| TC-SAV-022 | P1 | guest saved A; the sign-in is a 401 / session cleared mid-merge | 1. Start the merge. 2. Session ends (`signInRequired` / sign-out) before the PUTs finish | The merge stops; remaining rows stay in the guest copy; nothing is written to another account | unit: session generation change aborts the loop |
| TC-SAV-023 | P0 | account X has saved poses; guest copy empty | 1. As X open Saved (rows shown). 2. Sign out. 3. Open Saved | The guest sees the guest list (empty), never X's rows, with no flash of X's data; X's poses are not copied into the guest copy | automated: TC-SAV-023-signout-hides-account-saved.yaml (needs `E2E_EMAIL`) + unit: `resetForSessionChange` drops account rows; sign-out does not write to the guest store |
| TC-SAV-024 | P1 | account X saved P; account Y signs in on the same device | 1. Sign out X. 2. Guest saves Q. 3. Sign in as Y | Y gets Q (the device's guest set) and not P; X's account does not receive Q | unit: merge target is the account that signs in; pending-e2e (needs `E2E_EMAIL_B`) |
| TC-SAV-025 | P1 | guest | 1. Save a pose. 2. Kill and relaunch the app. 3. Library › Saved | The pose is still there (the guest copy persists on disk). A corrupted or empty guest file reads as an empty list, never a crash | unit: store reload from disk, corrupt file |
| TC-SAV-026 | P1 | guest | 1. Save any pose. 2. Open the paywall surfaces | Saving never shows the paywall, never asks for Premium; Save does not call `PremiumGate` | unit: save path has no entitlement dependency; automated: assertion in TC-SAV-017 that `paywall.*` never appears |
| TC-SAV-027 | P1 | guest saved poses | 1. Open Search / Poses catalogue. 2. Open a pose that was saved | The detail shows it as saved ("Remove from saved"), the catalogue row carries the saved flag; one tap removes it | unit: guest ids overlay the community read |
| TC-SAV-028 | P0 | guest saved A; account has B; the merge PUT is slow or hangs (offline / bad network) | 1. Sign in. 2. Open Library › Saved | The Saved read waits at most `GuestSavedMerger.readWait` (3 s) for the merge, then shows the account list (B) without spinning for the URLSession timeout. A guest store that is empty waits for nothing. When the merge finishes later, the list reloads and also shows A | unit: slow merge → read returns within the wait; merge completes → reload signal and list has A and B; empty store → no wait, no PUT |
| TC-SAV-029 | P1 | guest saved A; account has B | 1. Sign in (merge succeeds) | The merge only issues `PUT`; it never issues a `DELETE` on the server, and a pose the guest unsaved before signing in is not in the store so it is never sent | unit: recorded calls contain no unsave |
| TC-SAV-030 | P0 | guest, saved a pose from its detail | 1. Camera tab, open the pose picker (`camera.pickPose`). 2. Saved chip. 3. Pick the saved pose | The Saved chip lists the guest's saved pose (never the sign-in panel, even with `account_enabled` off), the pick closes the picker and the camera shows that pose's guide overlay | automated: TC-SAV-030-guest-camera-picker-saved.yaml + unit: `SavedSurfaceStage` / `CameraSavedScopePresentation` for a guest, picker read goes through the `.guest` route |
| TC-SAV-031 | P1 | guest (or account) with one saved pose, Library › Saved | 1. Tap the saved row to open its detail. 2. Stay on the detail for a couple of seconds. 3. Tap Back | Back shows the Saved list with the saved pose only; the catalogue is never drawn under the Saved segment, and the row is still there (AP-016: a restore timer put the catalogue's filter back while the detail was still open) | automated: TC-SAV-031-saved-detail-back-keeps-list.yaml + unit: a detail covering the list never schedules the filter restore, a disappearance with nothing covering still does. Reproduced on main: PENDING (credential rotation; the guest flow needs guest Save, which main lacks, and the signed-in variant needs the QA login). Static evidence: `git diff main..HEAD -- APSavedList.swift` adds only the test seam; `onDisappear` → `scheduleFilterRestore` → `APSavedFilterRestore.schedule` (grace 0.35 s) is unchanged from main, so the defect predates AP-014. |
| TC-SAV-032 | P2 | Saved open, a pose detail pushed from a row | 1. With the detail open, switch the dock tab (or otherwise tear the Saved surface down). 2. Return to the Poses tab | The Poses tab shows its own collection again, not Saved: the restore intent (Saved forces the saved collection while on screen and hands the Poses tab its previous collection back when the surface is really gone) also holds when the detail was the last thing on screen | unit: `testSwitchingTabsWhileADetailIsOpenRestoresTheCatalogueFilter`, `testBackFromADetailKeepsTheSavedCollectionInEitherCallbackOrder` |
| TC-SAV-033 | P1 | signed in with at least two saved poses, Explore > Settings > Saved (this Saved shares the Explore tab's model) | 1. Open a saved row's detail, stay 2 s. 2. Back (Saved), Back (Settings), Back (Explore) | Explore shows the catalogue (`poses.card.*`), not Saved rows: the detour left nothing that keeps the saved collection selected | automated: TC-SAV-033-saved-detail-back-then-leave.yaml (needs `E2E_EMAIL`) + unit: `testLeavingSavedAfterABackedOutDetailStillRestoresTheCatalogueFilter`. The flow goes through Settings because the Library tab and the dock build fresh models and could not see a stale filter. Mutation guard: with `restoreCatalogueFilter` empty this flow is RED (log attached) |
| TC-SAV-034 | P1 | guest with one saved pose, Library › Saved | 1. Open its detail. 2. Tap Remove from saved there. 3. Back | The detail stays open after the row leaves the list (no early pop, no re-push), Back shows the empty Saved state, no crash, no catalogue | automated: TC-SAV-034-unsave-from-detail-then-back.yaml + unit: `testUnsavingTheOpenPoseThenBackLeavesTheRestOfTheSavedList`. Reproduced on main: PENDING (credential rotation; no guest Save on main) |
| TC-SAV-041 | P0 | account with poses A, B, C saved; the device's catalog holds only some of them (a guest merge or a save right after sign-in wrote A and B) | 1. Sign in. 2. Open Library › Saved | The list shows A, B and C, not just the rows written locally: until the server has answered in this session the catalog is not taken as the whole list. With the server unreachable the rows that are there are shown | unit: `PosesAdapterTests` (saved rows the server has not confirmed) + TC-SAV-019 |
| TC-SAV-042 | P0 | signed in, exactly one saved pose, Explore > Settings > Saved | 1. Open its detail, stay 2 s. 2. Tap Remove from saved. 3. Back (Saved, now empty), Back (Settings), Back (Explore) | Explore shows the catalogue (`poses.card.*`), not the empty Saved panel (`saved.browseCommunity`) and no saved rows: removing the last pose replaces the row list by the empty panel, and the way out must still restore the catalogue | automated: TC-SAV-042-saved-last-unsave-then-leave.yaml (needs `E2E_EMAIL`) + unit: `testLeavingSavedWithTheListUnmountedStillRestoresTheCatalogueFilter` |

## Build 33: a detail opened from Explore shows the account's saved state (AP-018)

The community routes carry no saved flag, so a signed-in account used to see "Save pose" on a pose it had already saved
when it opened the detail from Explore. The model now overlays the account's saved ids (`GET /api/me/saved`, read once per
session, kept current by Save / Unsave) on the **detail's button only**: the Explore list keeps no saved badge. The server
API is unchanged. Design: `plans/261206-feature-b33/ap018/design.md`.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-SAV-035 | P0 | signed in as an account that saved pose P; app freshly relaunched (no in-memory state) | 1. Explore. 2. Open P. 3. Tap Remove from saved. 4. Back to Explore and open P again | Step 2: the control reads **Remove from saved** (never "Save pose"). Step 4: it reads **Save pose**. The Explore list shows no saved badge on any row | automated: TC-SAV-035-explore-detail-saved.yaml (needs `E2E_EMAIL`) + unit: `PoseDetailSavedStateTests` (saved id reads saved, other id reads Save, list rows stay unflagged) |
| TC-SAV-036 | P0 | guest saved pose P; account X signs in (the guest copy is merged onto X) | 1. Wait for the merge. 2. Explore, open P | **Remove from saved**; one tap removes it. A merge that lands after the first read is picked up (the ids are read again on the merge signal) | unit: merged guest save reads saved after `guestSavedMerged`; pending-e2e (the merge timing cannot be forced from a flow) |
| TC-SAV-037 | P0 | signed in, P saved | 1. Unsave P in Library > Saved (or from its detail). 2. Open P from Explore | **Save pose**. Saving it again reads **Remove from saved** without another account read | unit: unsave via toggle and via a confirmed state elsewhere, then re-save; account read count stays 1; a read that lands late never overrides a Save / Unsave confirmed while it was in flight |
| TC-SAV-038 | P0 | A signed in with P saved | 1. Sign out. 2. Open P from Explore. 3. Sign in as B who did not save P and open P | After sign-out P reads as the guest's own state (Save pose when the guest did not save it), after B signs in P reads **Save pose**: A's saved ids never survive a session change | unit: sign-out / account switch drops the ids; pending-e2e (needs `E2E_EMAIL_B`) |
| TC-SAV-039 | P1 | signed in, device offline or `/api/me/saved` answers 5xx | 1. Open a pose from Explore | The detail opens without delay and without an error. With a cached Saved list the button follows it; with none it falls back to the row's own state and offers Save. An unknown answer is never stored as "nothing saved" — also not by a Save / Unsave made while it is unknown, which must not turn the set into "only this pose" — and the next refresh reads again | unit: failing provider leaves `accountSavedIDs` unknown and the list loading; adapter falls back to the cached Saved rows, and throws (not empty) with nothing cached |
| TC-SAV-040 | P1 | signed in | 1. Open five different poses from Explore in a row | `/api/me/saved` is read once per session (and again on pull-to-refresh or a finished guest merge), never once per detail | unit: five reads of the state, provider call count 1; forced refresh makes 2; the read is capped (10 pages of 100 ids) and an empty page stops it, keeping what was read |

## Held for dev19 (the unsave fix)

`BUG-SAVED-18-01` (unsave tile unreachable) is fixed in `0cb55d1` and re-verified on build 22; **TC-SAV-003**,
**TC-SAV-010** and **TC-SAV-004** (whose setup empties the list) run again and seed their own data. The fix also
changed what the row ids mean: `poses.first-card` /
`poses.card.<id>` now sit on the open-pose link (thumbnail + copy), not on the whole row, so the trailing
unsave tile is addressed by `saved.unsave.<poseID>` (or, by text, `"Remove from saved"`) and never by a
row coordinate. The removal bar and its Undo action carry `saved.snackbar` / `saved.snackbar.undo`, so a
flow no longer has to race the four-second auto-dismiss with a text match alone.

## dev20 finding: the tap was a *save*, not a removal (fixed app-side)

TC-SAV-010 still failed on 1.1 (20) with the ids in place: the row stayed, the tile went back to its
enabled look, and there was neither `saved.snackbar` nor an error. The tap did reach the control — the
request it sent was the wrong one. `AppFeatureRoot` builds `PosesViewModel(service:bookmarkService:boundary:)`
without the bundle's `PoseFilterState`, and that slot was the only thing telling `PoseAPIServiceAdapter`
which feed to read, so the Saved screen read `/api/community/poses`, drew the community rows as saved
rows, and tapping "Remove from saved" on one of them saved it (`savedState == false` → the model sends a
save). A save from this surface had nothing to report, so the tap looked dead. The fix (model routes the
service by the filter it shows, plus a bar for an outcome that removed nothing) is in the Feature lane; the
observable change QA can use:

- the Saved list is the account's saved collection again, so an account with nothing saved reaches
  `saved.browseCommunity` (TC-SAV-004 is meaningful again) and an account with one saved pose shows one
  row, not the community feed's first window;
- a row's tile only offers a removal for a pose the model holds as saved, and renders the muted
  `controlFill` tile when it cannot;
- every outcome of that tap now shows a bottom bar: the removal (`saved.snackbar` + **Undo**), the failure
  (reason as the message, action **Dismiss**), or `Couldn't remove this pose.` when nothing was removed.

## dev21 finding: "Browse poses" landed on Settings (fixed app-side)

TC-SAV-004's panel button ran `dismiss()`, which pops one screen. Saved is pushed from Settings, so the tap
landed on Settings — the button promises the catalogue and delivered a settings list (QA's dev21 pass). The
tap now goes through the app root (`APBrowsePosesRule` → the root's own tab state + its Poses stack identity),
so it selects the **Poses tab** and lands at the **Poses root**: Saved and Settings are gone, the catalogue is
showing. Reached from the Poses More menu (one push away instead of two) the same tap shows the same Poses
root, and from another tab it just selects Poses (that stack is mounted fresh at its root).

What QA should see on dev22: tapping `saved.browseCommunity` leaves Saved for the Poses tab at its root —
`poses.open-search` and `poses.category.all` are visible, `saved.back` is not, and no Settings row
(`settings.account.row`) is on screen. The catalogue reloads (a fresh first window), the same thing a dock tab
switch does.

## dev21 finding: "Remove from saved" looked like it did not persist (dev20/dev21 server evidence)

The deploy's own HTTP log for the pass13 window (`railway logs --http --since 2026-11-02T21:00:00Z --until
2026-11-02T22:45:00Z`, 270 requests) answers this without guesswork:

- **`GET /api/me/saved` was never requested** — 0 times in that window. The Saved screen read
  `GET /api/community/poses` instead (160 requests), which is the route defect fixed in `62238d1`.
- Every removal is a **PUT followed by a DELETE** on the same pose id
  (`21:37:52.9 PUT → 21:37:57.2 DELETE`, `21:41:03.7 → 21:41:07.1`, `21:45:17.1 → 21:45:21.6`,
  `21:55:45.8 → 21:55:50.4`, `21:59:09.1 → 21:59:12.4`, `22:16:25.7 → 22:16:27.6`). The first tap was a
  **save** (the row was a community row, so the model's saved state was `false`), and only the second tap
  sent the removal.
- The `DELETE` goes out with the row's own pose id and the server answers **204**, so the unsave itself works
  once the row is genuinely saved — nothing is lost on the way to the server.
- Re-entering Saved after a `DELETE` fetched `/api/community/poses` again (no saved read), which is why the
  "full list" came back: the community feed was drawn as the saved collection. Nothing resurrected a row.

Build 22 behaviour, **verified** (TC-SAV-003/TC-SAV-010, dev22 SAV investigation 05:37–05:38 UTC): the first tap
on a saved row removes it (one `DELETE`, row leaves, `saved.snackbar` + Undo), leaving Saved and coming back
keeps it gone, and a relaunch keeps it gone too — the entry read is always a fresh saved collection
(`/api/me/saved`, fix `62238d1`). A failing request shows the error bar and leaves the row in place: it is
never removed optimistically.

## Accepted cosmetic deltas (do not raise as bugs)

Agreed with the Feature lane for this slice — the flows must not assert against these:

- the offline banner carries an "Offline" word row plus a wifi glyph (board draws the text only);
- the signed-out gate's button uses the secondary fill (board draws the primary);
- the failed-load **Try again** has no retry glyph and prints no status code.

## Assumptions

- Saved is reachable from **both** Settings (`settings.saved.row`) and the Poses More menu
  (`poses.header.saved`). The drafts use the Settings route (the boarded one, and the one with ids); the
  More-menu route stays covered by TC-SAV-001.
- Offline evidence uses the DEBUG-only `-AIPoseSavedOfflineFixture <n>` seam in
  `docs/qa/redesign-drafts/saved-paywall/subflows/saved-launch-offline.yaml` (first n rows cached). The
  real network-loss behaviour is unit/XCTest-mapped, because the simulator cannot cut the network for one
  app — it is compiled out of Release, so these cases run on a Debug build only.
- The snackbar and its Undo action now carry ids — `saved.snackbar` on the bar, `saved.snackbar.undo` on
  the reversible action **only** (a failure bar's action is a Dismiss and has no Undo id), and the row's
  unsave control is `saved.unsave.<poseID>`. The flows may still read the code-owned text ("Removed …",
  "Undo"); the ids are what makes "the bar never appeared" a finding instead of a guess about which of
  several "Remove from saved" labels was tapped.

## Build gate

This runs on **1.1 (18)**, where `1925f5c`/`6eab7c9` are ancestors and `saved.offlineBanner` exists. (On
1.1 (17) the slice's ids were absent, so only TC-SAV-001 ran there — see the drafts README for that run.)

## Requests to Feature (ids still worth adding)

| Id | Why | Used by |
|---|---|---|
| `saved.retry.button` | `saved.retry` covers the panel; the **Try again** button inside it would be nicer to address by id than by text | TC-SAV-009 |

Already delivered or superseded, kept for the record: `saved.offlineBanner` (delivered), `settings.saved.row`
and `settings.back` (delivered with the Settings rebuild), `saved.unsave.<poseID>`, `saved.snackbar` and
`saved.snackbar.undo` (delivered: the bar id, the Undo action id and the per-pose unsave id).
`saved.offline` / `saved.rowOffline.<poseID>` are superseded — the banner id plus code-owned text cover
them.
