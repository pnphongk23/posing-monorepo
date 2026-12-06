# AP-018 review 1 (independent, Opus high)

Candidate: `fix/ap018-explore-saved-state` @ `dc89e225`, diff `cfa188c6...dc89e225`.
Method: read the code, git and evidence logs only (no sim, no build, no Maestro).

## Verdict: APPROVED

No BLOCKER or MAJOR. Two MINOR items below, both safe to do after the merge: one is network cost and doc accuracy,
the other is a missing regression test. The code itself is correct on that path.

## Findings

| # | Sev | File:line | Failure scenario | Proposal |
|---|---|---|---|---|
| 1 | MINOR | `Features/AppFeatureRoot.swift:196-258` + `Features/Poses/PosesFeature.swift:1091,1688` | `screenContent` is a `switch tab`, so every tab change builds a new `PosesViewModel` (a new `@StateObject`) with `accountSavedIDs == nil`. Signed-in account: Explore → Camera → Explore ×5 sends **5** `GET /api/me/saved` (each one up to 10 pages × 100 public poses, ≈1 MB for an account with 1000 saves). Library and Create also read once per tab visit on the first detail they open, even though Library › Saved already has the rows. So the "read once per session" in TC-SAV-040 / design §3 is only true **per model instance**: `testTheAccountIsReadOncePerSessionNotPerDetail` proves it for one instance, not for the app. Not a correctness bug: the per-visit re-read even keeps Explore current after an unsave in Library. | Choose one: (a) keep the set at service/session level (e.g. on the adapter, reset by the same session event) so all three tabs share one read; or (b) accept the per-visit read and change TC-SAV-040 / design to say "once per Explore visit (per model)" and drop the pull-to-refresh claim (Explore has no pull-to-refresh, an accepted deviation). (b) is enough for build 33. |
| 2 | MINOR | `Features/Poses/PosesFeature.swift:722` (guard `token == savedIDsReadToken, isCurrentSession(ticket)`) + `iosAppTests/.../PoseDetailSavedStateTests.swift` | No test covers the case where a read is **still in flight when the session changes**. `testSignOutAndAccountSwitchDropThePreviousAccountsSavedIDs` signs out only after the read has finished. Mutation: drop both conditions from the guard and none of the 17 cases goes red (the two late-read tests use no boundary and no `force`, so the token never moves). If this guard regresses: A's read is slow → A signs out / B signs in → `resetForSessionChange` cancels the task → the adapter's `catch` answers from the cache (or the read answers late) → that set is written into B's model → B sees "Remove from saved" on A's poses, and a tap sends an unsave for B. The code is correct today. | Add one model case: `GatedSavedIDs` + a `SessionBoundary` with credentials A. Start `loadAccountSavedIDs()`, wait for `hasStarted`, run `signOut()` + `saveCredentials(B)`, then `answer(["explore-1"])`. Assert `accountSavedIDs == nil` and `savedState(explore-1) == false`. It should fail under the mutation above. |

## Checked, no finding

1. **Business logic / guest / session**
   - Guest: `savedPoseIDsRead()` is guarded by `hasSession()` (`PoseServiceAdapter.swift:962`). It returns `[]` and makes no network call. Mutation b kills this (adapter test).
   - Guest saves on the detail without being asked to sign in (`PoseDetailSaveGate` always `.toggle`), so no sign-in can happen while a detail is on screen.
   - Sign-out / account switch: `resetForSessionChange` cancels the read, bumps the token and sets `accountSavedIDs = nil` in the same main-actor turn as the scope's generation bump. I traced `beginRequest()`/`isValid()` and found no interleaving where the token matches but the ticket is stale. (The early `return` that skips `savedIDsRead = nil` is therefore unreachable.)
   - Read vs save/unsave: `savedOverrides` stays first in `savedState`. A late read never overrides a confirmed action; covered by 2 tests.
   - Merge: `guestSavedMerged` forces a re-read when a set exists or a read is out. If the merge lands before the first read, the first read already includes it.
2. **Composition fallback**: `service as? any PoseSavedIDsServing` matches only `PoseAPIServiceAdapter`, which is the only conformer. All three `PosesViewModel(...)` calls in `AppFeatureRoot` pass `poseServices.service` (the adapter). `init(bundle:)` passes `bundle.service`. Throwaway instances built inside `body` never run `.task`, so they make no network calls. Call count: see finding 1.
3. **Offline (known deviation)**: a set taken from the cache makes the next detail open read again. Reads are joined while one is out (`savedIDsRead`), so they do not pile up. The cache-sourced set stays in place while the re-read runs, so the button does not flicker. Each attempt costs one failed request plus one GRDB read of the cached table. Acceptable.
4. **Dispatch**: `savedPoseIDsRead()` is a protocol **requirement**, and the model calls it through `any PoseSavedIDsServing`, so dispatch is dynamic and reaches the adapter's implementation. The adapter's `savedPoseIDs()` calls its own concrete `savedPoseIDsRead()`, so both paths go through the `hasSession` guard. The default extension is used only by test stubs (`isFromCache: false`).
5. **"Sign in to view your saved poses" (`CameraFeature.swift:2965`)**: dead code. The `.signInRequired` branch can only be reached through `SavedSurfaceStage.resolve`, which never returns it (`PosesFeature.swift:2319-2323`: a resolved session is always `.list`). A guest cannot see this string. This diff does not touch it, so it is not a regression. (Removing the dead branch/copy is optional and out of scope.)
6. **Test quality**:
   - Mutations a–d each turn at least one case red. RED logs 3fef4bb1 / 7b243823 / cbbd8ede fail on the right assertions.
   - TC-SAV-035 asserts the state directly ("Remove from saved" after a relaunch that keeps the session, `assertNotVisible "Save pose"`, then unsave → reopen → "Save pose"). The baseline on main fails exactly at "Remove from saved" after the relaunch.
   - Server: `limit` max is 100 (`savedRoutes.ts`), so page size 100 is valid.
   - The only gap is finding 2.
7. **a11y id/text**: `settings.saved.row` is unchanged. No flow in `maestro/flows` asserts "Sign in to view" or "Saved poses. Sign in to view" (TC-SET-006 asserts ids only). The only "Sign in to view your saved poses" assertion is `assertNotVisible` in TC-CAM-033, which is still correct.
8. **Accepted deviation**: no pull-to-refresh on Explore. Not counted as a finding (see the doc note in finding 1).

Note (not a finding: low probability, and the same class of issue already exists for the offline Saved list since AP-013): the model reset (`SessionScope`) and the catalog clear (`SessionScopeCoordinator.clearSavedState`, an async DB write) are two separate subscribers. If B's first read fails within the few ms before the clear finishes, the fallback could read A's cached Saved rows. It needs a request failure right after a sign-in that succeeded.
