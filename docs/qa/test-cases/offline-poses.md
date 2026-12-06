# Offline poses

Business behaviour: **a pose the user already created, saved or opened must still show when the phone is
offline.** Owner requirement: "pose online của mình tạo, hoặc community mà đã load được, khi offline máy vẫn
cần phải show lên." No server or API change.

What "offline-ready" means, by owner of the bytes:

- **Community art** stays in the image cache (Caches, 200 MB / 30 days). Opening a community detail online
  also fetches the sizes the camera overlay and the original-photo viewer draw, so "loaded once" really means
  "usable offline everywhere".
- **My created poses** keep their rows in the catalogue database and a small downsampled copy of their art in
  Application Support (per account, excluded from backup, at most 50 MB or 30 poses, least recently viewed
  evicted first). The full-size skeleton is never stored. The copy survives iOS clearing Caches.
- **Sign-out / account switch** removes the previous account's created rows and art; an in-flight refresh
  cannot bring them back.

Offline copy is English only. A pose that was never opened online cannot be shown offline: the app says so
instead of a blank stick figure or a generic error. Rule: whatever is cached is always shown; copy only covers
what is not cached and never promises that data "will appear" in place of data already on the device. Copy:

- Created list offline with rows: banner "You're offline. Showing poses saved on this device." (`jobs.offline.banner`).
- Created offline with nothing kept: "You're offline. Poses you create will be kept here once they load online." (`jobs.empty.offline`).
- Pose not downloaded: detail note (`poseDetail.offlineNote`) and camera (`camera.guide.offline`, `camera.reference.offline`) say "Available when you're back online."
- Private detail never opened online: title "You're offline", line "Available when you're back online.", button "Try again". Any other load failure keeps the title "Couldn't load this pose".

Status legend: `automated:` = committed Maestro flow, `unit:` = XCTest, `pending-e2e` = needs the run-time
QA account (`E2E_EMAIL`/`E2E_PASSWORD`) or a way to cut the network that flows do not have.

The offline flows use the Debug launch argument `-AIPoseOfflineFixture YES`: every API call fails with
`notConnectedToInternet` and images load from cache only (Kingfisher `.onlyFromCache`). It is compiled out
of Release. A flow first runs online (warm), then relaunches **without** `clearState`.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-OFF-001 | P0 | fresh install, online | 1. Open a community pose's detail, then its camera. 2. Terminate the app. 3. Relaunch with `-AIPoseOfflineFixture YES`, no `clearState`. 4. Open the same pose again, then its camera, then the original-photo viewer | The detail hero, the camera skeleton overlay and the viewer's photo and skeleton all show from the device. No placeholder icon, no error, no spinner left running | automated: TC-OFF-001-community-opened-offline.yaml + unit: prefetch fills hero/overlay/viewer keys, `cachedOutlineExists` finds the processed entry |
| TC-OFF-002 | P0 | online once so the grid is cached, offline relaunch (fixture) | 1. Open a pose in the grid that was **never** opened online. 2. Open it in the camera. 3. Open the viewer | Detail keeps the cached thumbnail and the note says "Available when you're back online." (`poseDetail.offlineNote`); the camera shows "Available when you're back online." (`camera.guide.offline`) instead of the bare stick figure; the viewer says it is offline (`camera.reference.offline`, not "Check your connection" with a retry that cannot work). The notes show only for a connectivity failure; any other image error keeps the plain error state. No endless spinner, no generic error | automated: TC-OFF-002-community-unopened-offline.yaml |
| TC-OFF-003 | P0 | signed in, at least one finished created pose, online once on Library › Created | 1. Terminate. 2. Relaunch with the fixture, no `clearState`. 3. Library › Created | The finished jobs are listed with their thumbnails, the banner reads "You're offline. Showing poses saved on this device." (`jobs.offline.banner`), and "Nothing finished yet" is **not** shown. A failed refresh never empties the rows | automated: TC-OFF-003-created-list-offline.yaml (e2e) + unit: created rows survive a failed refresh |
| TC-OFF-004 | P0 | as TC-OFF-003, and the pose was opened once online | 1. Offline relaunch (fixture). 2. Library › Created › tap the pose. 3. Tap "Try this pose" | The private detail shows its photo and skeleton from the device copy; Try reaches the camera with the overlay drawn. The guide request failing does not show "Couldn't load this pose", and the offline note (`poseDetail.offlineNote`) is absent because the art is on the device | automated: TC-OFF-004-created-detail-offline.yaml (e2e) + unit: detail loader writes cache on success and falls back on a connectivity failure (only a real loss of connection, not TLS or a bad reply); the same shared loader serves the result screen and the Create home card, covered by unit tests only because opening a created pose from the result screen needs a real extraction job, which no Maestro flow can create without a server-side extraction |
| TC-OFF-005 | P1 | signed in, never created a pose, offline | 1. Library › Created | "You're offline. Poses you create will be kept here once they load online." (`jobs.empty.offline`) — never "Nothing finished yet", which would say there are none | unit: offline + no rows resolves the offline empty state (with the service tests) · pending-e2e |
| TC-OFF-006 | P0 | A has created poses cached; B has none | 1. As A, open Created, then a detail. 2. Sign out. 3. Sign in as B (or stay signed out) | A's created rows are gone from the list, from the detail fallback and from disk (Application Support copy removed). B never sees one of A's poses, online or offline | unit: `clearSavedState` removes created rows and the art folder · pending-e2e (needs `E2E_EMAIL` and `E2E_EMAIL_B`) |
| TC-OFF-007 | P0 | A signed in, a created refresh in flight | 1. Sign out / switch account while the refresh is out. 2. Let the refresh answer | The answer is dropped: no created row of A is written after the switch | unit: stale epoch write is skipped inside the transaction |
| TC-OFF-008 | P1 | many created poses | 1. Keep viewing/creating poses past 30 poses or 50 MB | The least recently **viewed** pose's art is dropped first; the one just viewed or written survives; the cap holds. A dropped pose still has its row and is re-downloaded when online | unit: art store ceiling (bytes and count), recency order, no-backup flag, per-account path |
| TC-OFF-009 | P1 | accounts + extraction were on in the last successful config fetch | 1. Cold launch offline (no launch-arg override for the switches) | Created and Saved stay available: the cached config is applied at first paint and a failed fetch never turns accounts or extraction off | unit: failed fetch keeps the persisted payload at first paint; fixture flag reader is nil in Release |
| TC-OFF-010 | P0 | signed in, a finished created pose listed online once on Library › Created but its detail never opened | 1. Offline relaunch (fixture). 2. Library › Created › tap the pose | Title "You're offline", line "Available when you're back online.", button "Try again" (`jobPoseDetail.retry`); never "Couldn't load this pose". A non-connectivity failure (server refusal, TLS) keeps "Couldn't load this pose" with the failure's own message | automated: TC-OFF-010-created-never-opened-offline.yaml (e2e) + unit: failure title follows the offline copy only |

## On-device check (owner)

Not automatable: it needs a real extraction. Create a pose → view the result on the result screen → force-quit the app → turn on airplane mode → open Library › Created › that pose. It must show its photo and skeleton and reach the camera overlay, with no "You're offline" or "Couldn't load this pose" screen. Unit tests cover the shared loader this path uses.

Also: a created pose opened only on cellular has no photo offline, as designed (extra art downloads are Wi-Fi only).

## Out of scope

- Private/created poses inside the camera pose picker (it only has All / Saved scopes today).
- Showing community poses that were never loaded, even as text.
- Syncing changes made offline (save/unsave offline stays as in [saved-bookmarks](saved-bookmarks.md)).
