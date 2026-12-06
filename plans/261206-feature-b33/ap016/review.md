# AP-016 review: Saved list falls back to the catalogue after Back from a detail

- Diff: `e162608b..310c058b`, one file: `mobile/iosApp/iosApp/Features/Poses/APSavedList.swift`
- RED tests: `APSavedListTests` (AP-016 block), Maestro TC-SAV-031/033/034, `docs/qa/test-cases/saved-bookmarks.md`
- Evidence read: `green-summary.md`, `green-unit.log`, `green-flow-03{1,3,4}.log` (sim iOS 26.1, 7CC9393C). I did not build or run the sim (the slot is in use), so everything below comes from reading code and logs.

## Verdict: CHANGES_REQUESTED

BLOCKER 0 · MAJOR 4 · MINOR 2

What is right: on iOS 26.1, the main path TC-SAV-031 (open a detail, read it > 0.35 s, Back) is truly fixed. The RED run caught `poses.card.*` and GREEN passes. The state machine handles both callback orders on a normal Back. Switching tabs while the detail is open is also correct, because `AppFeatureRoot.screenContent` is a `switch tab` that tears down the whole stack, so `detailDisappeared → restore` is the right signal.

What blocks approval: the "is a detail covering the list" flag (`detailCover.openedPoseID`) is cleared only from inside `APSavedList`. That view is not always mounted, and its `onAppear` does not always mean the detail is gone. That produces one confirmed regression and one plausible regression. TC-SAV-033 does not guard the behavior it names.

---

## MAJOR-1 (regression, confirmed by code reading): "covered" gets stuck after unsaving the last pose in its detail, and Explore loses its catalogue

- Location: `APSavedList.swift:1012-1020` (clears only in `APSavedList.onChange`/`onAppear`), `APSavedList.swift:388` (reads `detailCover.openedPoseID`), `PosesFeature.swift:2328-2336` (`.empty` shows `APSavedEmptyPanel`, not `APSavedList`).
- Scenario: Explore → Settings → Library › Saved (`SettingsScreen.swift:207`; this Saved screen uses **the Explore tab's model**). There is exactly 1 saved pose.
  1. Open the detail (`openedPoseID = X`, `detailCover.openedPoseID = X`).
  2. Tap "Remove from saved". `model.state` → `.empty` → `listBody` switches to `APSavedEmptyPanel` → **`APSavedList` is removed**. Its `onChange` never runs and its `@State openedPoseID` is gone, but `detailCover.openedPoseID` is still `X`.
  3. Back. The surface's `onAppear` and the detail's `onDisappear` are both fine, but nobody clears `detailCover.openedPoseID`.
  4. Back to Settings. The surface's `onDisappear` sees `coveredByDetail: true` (stale) → it cancels and does **not schedule** the restore. No callback comes after that.
  5. Back to Explore. The Explore model is still on `.saved` (empty), so Explore shows the empty saved collection instead of the catalogue, until the person switches tabs (which builds a new model).
- Before this fix: every `onDisappear` scheduled the restore, so step 4 put the catalogue back. This is a **new regression**. It also breaks the invariant the diff comments claim ("a stale 'detail open' would make the next real departure look like a cover"). The guard only works while the list has ≥ 2 rows.
- Suggested fix: never decide "covered" from state owned by a view that can unmount. Minimum: inside the destination, `.onDisappear { detailCover?.openedPoseID = nil; detailCover?.detailDisappeared() }`. The destination always gets `onDisappear`, even after its row is gone. Better: see the shared direction under MAJOR-2.
- Missing test: there is no flow for this path. Add a Maestro TC (e.g. TC-SAV-035): Explore › Settings › Saved (1 pose) → detail → Remove from saved → Back ×3 → Explore has `poses.card.*` (more than one card) and no `saved.browseCommunity`. It must be RED on `310c058b`.

## MAJOR-2 (plausible, needs a device check): a cancelled swipe-back re-arms the old timer

- Location: `APSavedList.swift:1015` (`.onAppear { closeDetail() }`), `APSavedList.swift:388`.
- Scenario: on the detail, start an edge swipe back, then release before the threshold (cancel). In NavigationStack (iOS 16+), the view underneath gets `onAppear` when the interactive gesture starts, and if the gesture is cancelled it gets `onDisappear` again (UIKit's viewWillAppear → viewWillDisappear on cancel).
  1. Gesture starts: the surface's `onAppear` → `surfaceAppeared()` (`covered = false`); `APSavedList.onAppear` → `closeDetail()` sets `openedPoseID = nil` **and** writes the selection binding to nil while the detail is still on screen.
  2. Cancel: the surface's `onDisappear` → `coveredByDetail: detailCover.openedPoseID != nil` = **false** → `schedule(restore)`.
  3. 0.35 s later `model.filter = entryFilter` while the detail is still open → Back shows the catalogue under the Saved segment. That is exactly the AP-016 bug.
  Writing `openedPoseID = nil` mid-gesture can also make SwiftUI pop the detail or leave it out of sync (destination on screen, selection nil).
- I have not run this. Please record evidence: an XCUITest or a manual run on the sim (partial edge swipe → release → wait 2 s → Back → Saved still has 1 row, no `poses.card.*`). Also check iOS 16/17 if a sim is available.
- Suggested fix (shared direction, also closes MAJOR-1 and MAJOR-4): decide "teardown" **when the timer fires**, from visibility facts each view reports itself, not from a flag computed when the timer is scheduled.
  - `APSavedDetailCover` holds `detailVisible` (the destination's `onAppear` sets it true, `onDisappear` sets it false), and the surface holds `surfaceVisible`.
  - Any disappearance (surface or detail) schedules a check. When the grace runs out, restore only if `!surfaceVisible && !detailVisible`.
  - Remove `.onAppear { closeDetail() }`. `openedPoseID` then only drives the link, not the restore decision.
  - This does not depend on callback order (Back in either order, a cancelled swipe always ends with the detail visible) and does not depend on whether `APSavedList` is mounted.
  - Extra unit tests for the state machine: "surface appear → surface disappear while the detail is still visible → no restore", and "detail disappears, list does not come back → restore".

## MAJOR-3 (test quality, confirmed): TC-SAV-033 cannot fail because of the restore logic

- Location: `mobile/iosApp/maestro/flows/TC-SAV-033-saved-detail-back-then-leave.yaml`, and the TC-SAV-033 row in `docs/qa/test-cases/saved-bookmarks.md:60`.
- Why: `dock.explore` → `AppFeatureRoot.screenContent` builds `PosesScreen` with a **fresh** `PosesViewModel` (default `filter = .community`, `PosesFeature.swift:218`). The Library model, where the restore happened or not, has already been destroyed. Explore always shows the catalogue whether the restore ran or not. `green-summary.md` itself notes that 033 "had no failed step in the RED run": it passes on both sides.
- Also, `testLeavingSavedAfterABackedOutDetailStillRestoresTheCatalogueFilter` hardcodes `coveredByDetail: false` on the second disappearance. The real risk is the view computing `true` from a stale `openedPoseID` (MAJOR-1), and that unit test cannot see it.
- Suggested fix: point 033 at the path where the shared model is visible: Explore → Settings → Saved → open detail, stay 2 s → Back → Back (Settings) → Back (Explore) → assert the catalogue (`poses.card.*` visible, Saved's `saved.unsave.*` not visible). Prove it is a real guard by running it against a mutation (e.g. an empty `restoreCatalogueFilter`, or always `coveredByDetail: true`) and attaching the RED log. Update the "Automated" cell of TC-SAV-033 to the new route.

## MAJOR-4 (plausible, existed before the fix, same symptom): the detail re-pushed after Try pose → Close camera, then Back

- Location: `APResumedDetail` (`CreateHomeScreen.swift:517-550`, mounted on `LibraryScreen.swift:90`), `APSavedList.swift:388`.
- Scenario: Library › Saved → detail → "Try pose" (`openCamera` → `tab = .camera`, the Library stack is destroyed) → Close → `tab = .library` (fresh model, `filter = .community`, `librarySegment` still `.saved`) → `APResumedDetail` pushes the detail again through its own `isActive` link. That link is **outside** `APSavedDetailCover`, so `openedPoseID` is nil. If the surface had mounted/appeared before the push finished (the session resolves async while the push animates), its `onDisappear` gets `coveredByDetail: false` → restore → `filter = .community` → Back shows the catalogue under Saved (`.task` is guarded by `didPrepare`, so nothing reloads Saved).
- This path also failed before the fix and depends on timing, but Try pose is the main CTA on the detail, so users hit it often. If the TL does not want to widen AP-016, split it into a follow-up ticket with its own TC. Do not drop it.
- Suggested fix: (a) as a safety net, in the surface's `onAppear` with `didPrepare == true`, if `model.filter != .saved` then run `APSavedEntry.prepare` again (lose the cursor only when things are already wrong rather than show the catalogue); and/or (b) hoist the cover to `SavedPosesScreen`/`LibraryScreen` so the resumed detail also reports `detailVisible`.
- Suggested TC: Library › Saved (1 pose) → detail → Try pose → Close → wait 2 s on the re-pushed detail → Back → Saved has 1 row, no `poses.card.*`.

---

## MINOR-1: retain cycle `APSavedDetailCover` ↔ closure ↔ a copy of `APSavedSurface`

- Location: `APSavedList.swift:381-383`.
- `{ [self] in … }` captures a copy of the struct. That copy holds `_detailCover` (the State location → the same `APSavedDetailCover` instance) → the instance holds the closure → cycle. The copy also holds `model` (`PosesViewModel`), `filterRestore`, `undo`, `offline` and the `content` closure. Every Saved mount leaks a set of objects, including the Library/Explore model, which is rebuilt on every tab switch. This contradicts the stated invariant on the model ("a throwaway instance … neither leaks"). A leaked model still listens to `.guestSavedMerged`, so if its filter is stuck on `.saved` (MAJOR-1) it fires `load()` from a dead screen.
- Suggested fix: move `entryFilter` and a weak `model` into `APSavedFilterRestore`, so the closure only needs `[weak filterRestore]`; or capture `[weak filterRestore, weak model]` and read `entryFilter` through a reference box. Do not capture `self`.

## MINOR-2: the unit tests protect the state machine but not the view wiring

- `APSavedListTests` only calls `APSavedFilterRestore` with sequences the test author chose. The real failures live in the wiring: when `openedPoseID` is written or cleared, whether `APSavedList` is mounted, and the `APResumedDetail` link. Only Maestro covers that, and only the 2-3 main paths. Once you move to fire-time checks (MAJOR-2), add state-machine cases for "cancelled swipe" and "the detail disappears while the list stays covered by another layer", plus the Maestro flows from MAJOR-1/3/4.

---

## Regression risk checked (no finding)

- **Double push / immediate pop with the deprecated `NavigationLink(tag:selection:)` inside NavigationStack:** each row has its own tag and there is one shared `openedPoseID`. `loadMore` appends rows while the detail is open, so `onChange` keeps the id (it is still in `ids`) and nothing pops. TC-SAV-034 shows that removing the row does not pop or re-push on iOS 26.1. On iOS 15 (NavigationView), removing the active link usually pops the detail early. That was already true with `NavigationLink(destination:)`. If it happens, Back still recovers correctly (see MAJOR-1 for the stale flag). It was not run on iOS 15/16, so this remains a residual risk.
- **Sheets (sign-in, share):** they do not fire `onDisappear` on the surface, so no restore.
- **Deep link:** nothing pushes straight into Saved; the only external entry is `APResumedDetail` (MAJOR-4).
- **TC-SAV-031/034 assertions:** strong enough. 031 has a positive check (Saved segment selected, `saved.unsave.*`) and a negative one (`poses.card.*`, which RED caught); 034 asserts it is still on the detail after the unsave, plus the empty panel, plus no catalogue. Missing: the step after 034 (leaving Saved), which is MAJOR-1.

## To get APPROVED

1. Fix MAJOR-1 and MAJOR-2 (preferably with the fire-time check), and remove `.onAppear { closeDetail() }`.
2. Fix the MINOR-1 cycle.
3. Rewrite TC-SAV-033 so it runs through Explore › Settings › Saved and attach a RED log from a mutation. Add the TC for MAJOR-1 (RED on 310c058b, GREEN after the fix).
4. Record evidence for the cancelled swipe-back (MAJOR-2).
5. MAJOR-4: either fix it plus a TC, or open a follow-up ticket with the TL's agreement, noted here.

---

# Round 2 — `d005a689..fbf042fa` (+ merge `2f2bf016` of AP-014, `7a632fc2` docs)

Read the code and the evidence (`red-r2b-*.log`, `green-r2-*.log`, `green-r3-unit*.log` 42/0). No build or sim run. Decisions already settled are not reopened: 042 stays as a guard (green on 310c058b), MAJOR-1's red proof is the unit test `APSavedListTests:1088`, and MAJOR-2 is covered by a unit test plus the owner's real-device checklist.

## Verdict: CHANGES_REQUESTED

BLOCKER 0 · MAJOR 1 · MINOR 3

The new design (decide when the grace runs out, from `surfaceVisible`/`detailVisible`; the surface wraps every state including empty; the detail reports itself through the model) is the right direction and closes the root cause of round 1. One item is left: one line plus one unit test.

## Status of round 1 items

| Item | Status | Basis |
|---|---|---|
| MAJOR-1 stuck flag after the list unmounts | **Fixed** | "Covered" no longer depends on `APSavedList`; `APSavedSurface` reports appear/disappear for every panel, the detail reports through a token. Note: 042 is green on 310c058b, so my exact repro from round 1 did not happen on iOS 26.1. I accept that decision; the new design removes the dependency anyway. |
| MAJOR-2 cancelled swipe | **Fixed by design** | `scheduleCheck` (`APSavedList.swift:310`) reads the state when the timer fires; `testACancelledSwipeBackWithTheDetailStillOpenDoesNotRestore` (1114). Real device: owner checklist (settled). |
| MAJOR-3 vacuous 033 | **Fixed** | 033 goes through Settings › Saved (the Explore model) and asserts `poses.filter.community`; the mutation fails exactly on that assert (`red-r2b-flow-033-mutated.log:75`, rc=1). |
| MAJOR-4 detail re-pushed after the camera | **Fixed in one order only** → see R2-MAJOR-1 |
| MINOR-1 retain cycle | **Fixed** | No closure stored on a view; `entryFilter` + `weak model` live in `APSavedFilterRestore`; the sink is `[weak self, weak model]`. |
| MINOR-2 view wiring not tested | **Partial** | The new tests drive the events but still call `restore.detailAppeared()` directly, bypassing `attach` + `PosesViewModel` tokens. That is exactly where R2-MAJOR-1 hides. |

## R2-MAJOR-1 (plausible, confirmed by reading code): `attach(model:)` does not sync detail state that already exists

- Location: `APSavedList.swift:282-289`. `attach` only subscribes to **future** changes from `detailVisibilityChanges` and never reads `model.hasVisibleDetail`. `detailVisible` starts at `false`.
- Scenario (the same MAJOR-4 path): Library › Saved → detail → Try pose → Camera → Close → `tab = .library` (fresh model, `segment == .saved`). `APResumedDetail` (on `LibraryScreen.onAppear`) pushes the detail straight away → `PoseDetailScreen.onAppear` → `model.detailAppeared(token:)` (`PosesFeature.swift:1615`) → the event goes out **with nobody subscribed yet**. `SessionPresenceModel` resolves asynchronously (`isResolved` starts `false`), so `APSavedSurface` only mounts afterwards. If it mounts while the push is still animating, its `onAppear` → `attach` (detailVisible = false) → `surfaceAppeared`. When the push finishes, its `onDisappear` → `scheduleCheck` → when the timer fires, `!surfaceVisible && !detailVisible` → restore → `filter = .community` → Back shows the catalogue under Saved (`.task` is guarded by `didPrepare`, so Saved is not reloaded).
- `testADetailPushedAgainAfterTheCameraKeepsTheSavedCollection` (1140) only covers the favourable order (`surfaceAppeared` before `detailAppeared`) and does not go through `attach`, so it stays green.
- Fix: in `attach`, sync before subscribing: `detailVisible = model.hasVisibleDetail` (also when attaching the same model again, so put it before the `guard`).
- Test (should be RED today): `model.detailAppeared(token: t)` → `restore.attach(model: model)` → `surfaceAppeared()` → `surfaceDisappeared()` → wait past the grace → `XCTAssertEqual(model.filter, .saved)`; then `model.detailDisappeared(token: t)` → `surfaceAppeared()` → still `.saved`. Add one more case that goes through `attach` + a token for the normal order, so the sink is tested.

## R2-MINOR-1: 033/042 tagged `e2e` on a false premise, so they are skipped in the default run; 042 changes the shared QA account

- 033's comment says "Saved from Settings asks a guest to sign in", but `SavedSurfaceStage.resolve` (`PosesFeature.swift:2245`) always returns `.list` for a guest, and the `settings.saved.row` link has no condition. Because of the `e2e` tag, `run.sh:98` drops both flows when `E2E_EMAIL` is missing (which was the PENDING state from the credential rotation), so the guards for MAJOR-1/3 do not run in the default suite.
- 042 empties the shared QA account's Saved (up to 8 unsaves) and then saves one pose back. Run in parallel on slot 2 with the same account, other Saved flows will be disturbed.
- Suggestion: rewrite 033/042 for a guest (`guest-save-first-pose` like 031/034), drop `e2e`. This removes the credentials, the cleanup loop and the shared state.

## R2-MINOR-2: the restore on a real teardown depends on the Task capturing `self` implicitly

- `scheduleCheck` captures `[weak self]`; `APSavedFilterRestore` is only held by the `@StateObject`, and `deinit` cancels the task. The restore still runs after the surface is removed only because the `Task` closure in `schedule` (`APSavedList.swift:300-301`) reads `grace` → it holds `self` strongly until the sleep ends. Hoisting `let ns = …` out of the Task (an innocent refactor) would make `deinit` cancel every teardown restore, and no current test would catch it (every test keeps `restore` alive through the sleep).
- Fix: capture explicitly (`Task { @MainActor [self] in … }`) plus a comment, and add a test: create `restore` in a `do {}` scope, call `surfaceDisappeared()`, drop the reference, wait → the filter has been restored.

## R2-MINOR-3 (AP-014 territory, pass to its owner): the a11y label on the Settings › Saved row is out of date for guests

- `SettingsScreen.swift:216` reads "Saved poses. Sign in to view" for a guest, but the screen shows the guest's own list (AP-014). VoiceOver says the wrong thing. Not in AP-016's scope; record it for AP-014.

## Answers to the TL's three questions

1. **Detail tokens leaking when the detail is opened from Explore/Search:** I found none. The token is the `PoseDetailScreen`'s `@State`; inserts and removals are idempotent (`Set`), removed in `onDisappear`; the model belongs to the tab and is dropped with the tab on a switch; sign-in is a `.sheet` (no `onDisappear`). Explore/Search details register on the Explore model, but Settings › Saved is never on screen at the same time as an Explore/Search detail (that detail has already popped). Remaining risk: if SwiftUI ever drops an `onDisappear`, `hasVisibleDetail` would get stuck at `true` and Settings › Saved would never restore. I found no path where that happens; after the R2-MAJOR-1 fix (syncing on attach) that dependency is a bit stronger, so keep removal idempotent and do not swap the token on re-render.
2. **Resetting tag/selection when the row disappears, and re-push after Undo:** correct, no re-push. `onChange` (`APSavedList.swift:1016`) sets `openedPoseID = nil` when the open row leaves, so an Undo (the snackbar only exists on the surface, after Back) or a re-save brings the row back with `selection == nil` and nothing is pushed. Without the reset, the selection would still hold the id and the re-inserted link would push the detail again by itself. Residual risk (not a finding): a re-save **while the detail is still open** gives an inactive link next to a destination pushed by a link that no longer exists; that is expected to be harmless on NavigationStack, but 042 only re-saves at the end through Explore, so this case is not covered.
3. **AP-014 merge vs Saved for guests:** no semantic conflict. The merge does not touch `APSavedList.swift`; in `PosesFeature.swift` it only lets the `guestSavedMerged` observer reload even while a read is out. Interaction: a merge while Saved is covered by a detail → `load()` → skeleton → `APSavedList` unmounts (`openedPoseID` resets), but `APSavedSurface` wraps every state, so the surface/detail events and the restore are unaffected. The observer only reloads when `filter ∈ {.saved, .all}`; after a teardown the filter is back to `.community`, and MINOR-1 is fixed, so no leaked model fires a ghost reload.

## To get APPROVED

1. R2-MAJOR-1: sync `detailVisible` in `attach` + a unit test through `attach`/token (RED before the fix, GREEN after).
2. R2-MINOR-2: capture `self` explicitly in `schedule` + the teardown-without-a-reference test (can go in the same commit).
3. R2-MINOR-1/3: TL decides (guest version of 033/042 now or as a ticket; MINOR-3 to AP-014).

---

# Round 3 — `47bcc26e..58ab7f7a`

Read the code and the evidence; no build or sim run. R2-MINOR-1 (033/042 as guest flows → AP-019) and R2-MINOR-3 (Settings › Saved label → AP-018) are outside this verdict, as the TL decided.

## Verdict: APPROVED

BLOCKER 0 · MAJOR 0 · MINOR 0

## Status of round 2 items

| Item | Status | Basis |
|---|---|---|
| R2-MAJOR-1 attach misses a detail already on screen | **Fixed** | `attach` reads `detailVisible = model.hasVisibleDetail` before the `guard` (21339087), so it also re-syncs on every `onAppear` with the same model. `testASurfaceAttachedAfterTheDetailAlreadyAppearedKeepsTheSavedCollection` goes through the real `model.detailAppeared(token:)` → `attach` path; RED fails exactly at `APSavedListTests:1177/1182` (`community` ≠ `saved`, `red-r4-unit-full.log:72-73`), GREEN 45/0. |
| R2-MINOR-2 restore depends on an implicit capture | **Fixed** | `Task { @MainActor [self] in … }` + a comment (de40e3c8). `testTheRestoreAfterATeardownRunsEvenWhenNothingElseHoldsTheObject` releases the object in a `do {}` scope. |
| MINOR-2 (round 1) view wiring untested | **Fixed** | `testTheDetailTokenTellsTheSurfaceWhenTheDetailIsUpAndDown` tests the sink `detailVisibilityChanges` → `detailAppeared/Disappeared` through tokens, including the real leave → `.community`. |

## Checked again, no finding

- **Callback order after the sync:** on Back with the surface first, `attach` sees the token still present → `detailVisible = true`; then the detail's `onDisappear` → sink → `false` + a check → the surface is visible, so no restore. With the detail first, the token is already gone → `false`, the surface is visible. Cancelled swipe: the surface's `onAppear` re-syncs to `true` while the detail is still there. All three orders keep `.saved`.
- **Explicit `[self]`:** the Task holds the object only until the grace ends (or until the next `schedule` cancels it). No lasting cycle, and the view no longer stores a closure.
- **The two tests that were green in RED** (token order, released object) are guards declared up front, which is right: before the fix the object was already held implicitly through `grace`. The released-object test does go red under the mutation it names: without a strong capture, the only thing holding the object is the local in `do {}` → `deinit` cancels the task → the filter stays `.saved`. A mutation log is not required; it would be nice to have.
- **Evidence:** GREEN on tip `de40e3c8` (on top of merge 2f2bf016): APSavedListTests 45/0, full unit 1424/0 (`green-r4-full.log`), TC-SAV-031/033/034/042 rc=0. Pre-merge (full 1421/0, every TC-SAV-*/TC-OFF-* rc=0) ran on 2f2bf016, **before** the two round 3 fixes. The fixes only touch `APSavedFilterRestore` (one sync line, one explicit capture) and the 4 AP-016 flows were rerun on the tip, so I accept it. Also, `TC-SAV-013` rc=0 there means **skipped** (manual-ax, "no flow left to run"), not run. `green-summary.md` states this correctly; just don't count it as a pass in the release notes.

## Still open (not blocking)

- Real device: the owner's checklist for a cancelled swipe-back (start the swipe, release halfway, wait 2 s, Back → Saved still has its list).
- AP-019 (033/042 as guest flows, out of the shared QA account) and AP-018 (label) follow their own tickets.
