# AP-013 — Offline poses: diagnosis (no code or test changed)

Requirement (owner): "Offline: những pose online của mình tạo, hoặc community mà đã load được, khi offline máy vẫn cần phải show lên."

## 1. How it was measured

- App: Dev scheme build of `feat/ap013-offline-poses`, sim CF871F97 (slot 2, iPhone 16, iOS 26.1), Maestro driven.
- Server: production, through a local pass-through proxy (`/tmp/ap013/proxy.py`, port 18080). The app ran with `-AIPoseAPIBaseURL http://127.0.0.1:18080`; the proxy rewrites image URLs in JSON to itself, so **killing the proxy cuts the API and every image**. `/tmp/ap013/proxy.log` shows no request after the kill, so "offline" is proven, not assumed.
- Account / fixture: E2E account A (credentials read-only from `e2e.local.env`, never printed). It has 1 finished job "Golden hour lean" (`eac49c4b…`, pose `fffc7b6b…`) and 1 saved pose "Compact Curl" (`2435012c…`). Community: first 2 pages (20 poses) loaded online; only "Block Side-Sit" was opened (detail, camera, viewer).
- Definitions: **warm offline** = app stays running, network dies. **Cold offline** = app terminated, relaunched without clearing state, network down.
- Not run: Saved warm offline as its own pass (cold passes, so it is not the weaker case). Private pose in the camera offline (no entry reaches it, see 3).
- Fidelity gap: `-AIPoseAccountsEnabled YES` and `-AIPoseExtractPoseEnabled true` were forced by launch args in every run, so these runs do **not** independently prove the AppConfig answer in section 5.

Screenshots: six key images are kept here as compressed JPEGs (`before-*.jpg`); the full set of 33 PNGs is in `~/ai-pose-evidence/ap013/` (outside the repo).

## 2. Matrix (surface × offline state)

| Surface | Warm offline | Cold offline | Why / evidence |
|---|---|---|---|
| Explore list (loaded pages) | SHOWN | SHOWN | Catalog rows are in the GRDB `Pose` table (`PoseCatalogBucket.community`, `DatabaseRepositories.swift:72-75`); card art is a Kingfisher disk entry under the grid processor key (`PosesFeature.swift:1396`). `before-B1-01`, `before-C1-01`. Pages never loaded are of course absent. |
| Community detail, **opened before** | SHOWN | SHOWN | Hero is cached under the hero processor key (`PosesFeature.swift:1771`). `before-B1-02`, `before-C1-02`. |
| Community detail, **never opened** (e.g. Compact Curl) | not run | **NOT SHOWN** | Grid thumbnail is cached, but the hero uses a different size so a different key (`:1396` vs `:1771`); result is a grey person icon with no offline message. `before-D1-01`. |
| Detail skeleton / overlay in camera, opened before | SHOWN | SHOWN | `CameraCanvas.swift:320` key was filled online. `before-B1-03`, `before-C1-03`. |
| Camera viewer (original + skeleton), opened before | SHOWN | SHOWN | `CameraReferenceViewer.swift:122/140`. `before-B1-04`, `before-C1-04`. |
| Camera overlay / viewer, **never opened** | not run | **NOT SHOWN** | Stick-figure placeholder, empty thumbnails, no overlay, no message (`before-C1-07`, `before-D1-02`); viewer says "Couldn't load the original photo — Check your connection" with Try again (`before-D1-03`). No endless spinner, but also no offline state. |
| Camera picker (All) | SHOWN | SHOWN | Rows come from the same cache. Picking a never-opened pose then hits the row above. `before-B1-05`, `before-C1-05`. |
| Camera picker, private/created poses | **NOT SHOWN** | **NOT SHOWN** | Picker has only All / Saved scopes (`CameraFeature.swift:2117-2125`); private poses are not in All even online (`before-F2-03`). |
| Library › Created list | SHOWN (only while the process lives) | **NOT SHOWN, wrong empty state** | `JobsService` keeps rows in `@Published` memory only (`JobsService.swift:228-234`); cold start has nothing to read, and the screen says "Nothing finished yet — Finished jobs stay here for 30 days" with an offline banner (`JobsScreen.swift:435`, banner `:273-293`). `before-G2-01`, `before-F4-02`. This is the most misleading failure. |
| Private pose detail (from Created) | **NOT SHOWN** | not reachable (list empty) | Detail is network-only: `getGuide` → "Couldn't load this pose — Could not connect to the server" (`JobPoseDetailLoader.swift:27`). Fails even warm, with the row on screen. `before-G2-02`. |
| Private pose in camera | not reachable (detail fails) | not reachable | `before-G2-03` is the same error screen. Online works (`before-F2-02`). |
| Library › Saved | not run separately | SHOWN | Saved bucket + cached thumbnail (`before-F4-05`, `before-F4-01`). |

## 3. Causes of each failure

1. **Created has no persistence.** No Created bucket exists (`PoseCatalogBucket` has only `community`, `saved`); `JobsService` rows are volatile, so a cold offline launch shows an empty list, and the empty state does not distinguish "offline" from "nothing".
2. **Private detail has no cache path.** The loader goes straight to `getGuide`; nothing is written on success and nothing is read on failure.
3. **Image cache keys are per call site.** Kingfisher keys = URL + processor identifier. Grid (`:1396`), hero (`:1771`), camera overlay (`CameraCanvas.swift:320`) and viewer (`CameraReferenceViewer.swift:122/140`) each use a different downsample size. "Loaded" only means "cached for the surface that loaded it". A pose seen in the grid is not offline-ready for detail or camera.
4. **Last-pose probe uses the wrong key (code-read, not run).** `CatalogueCameraLastPoseResolver.cachedOutlineExists` calls `ImageCache.default.isCached(forKey: url.cacheKey)` without a processor (`CameraEntry.swift:238-240`). Entries are stored under the processed key, so the probe can answer "not cached" for an overlay that is on disk. `AppImage.isCached(url, points:)` (`AppImage.swift:163`) already does it right.
5. **No offline state for never-opened poses.** Detail, camera and viewer show a generic placeholder/error; the owner asked for a clear offline state.
6. **Created list downloads the full-size art.** The row thumbnail URL is the 4,023,598 B skeleton-size PNG (`proxy.log`, `thumbnail.png` and `skeleton.png` have identical size). Kingfisher stores only the downsampled result (largest cached file 714 KB), so disk is fine, but the download is the cost and cannot change without a server change.
7. **Account scoping.** `SessionScopeCoordinator.swift:123` → `clearSavedState()` (`PoseServiceAdapter.swift:676`) clears saved state only. `JobsService.resetForSessionChange` clears memory (`:267-279`). Anything new that is persisted per account must hook in here or it leaks across accounts. Kingfisher entries are not account-keyed (community art is public, private art is not; see design).

## 4. Measured cache size (after the browsing above)

| Store | Size | Detail |
|---|---|---|
| Kingfisher disk (`Library/Caches/com.onevcat.Kingfisher.ImageCache.default`) | 7,584 KB, 21 files | largest 714 KB. After the community-only pass it was 4.6 MB / 14 files. |
| GRDB `databases/aipose.db` (+wal/shm) | 239 KB, 20 `Pose` rows | community catalog cache. |
| URLCache `Caches/posing.camera.app` | 304 KB | |

Existing ceiling: Kingfisher 200 MB disk, 30 days, 64 MB memory (`AppImage.swift:26-44`). The DB has no ceiling but rows are tiny.

## 5. AppConfig: does an offline launch hide Created / private poses?

Code-read: no, not after a first successful fetch. `AppDelegate.swift:65-97` paints from the cached payload in UserDefaults (`app_config_payload`), and only an applied fetch overwrites it. Observed: with flags forced by launch args, the Created and Saved tabs are present on a cold offline launch (`before-F4-01/02`). **Not independently proven** (args override). Fresh install that never reached the config fails closed (extract off, Create hidden) by design. Proposed unit test below covers the cached-payload path without args.

## 6. Minimal design (no server/API change, reuse existing infrastructure)

1. **Created persistence, reusing the catalog cache.** Add a `cache:created` bucket to `PoseCatalogBucket`; store finished jobs' poses in the existing `Pose` table (it already has `ownerAccountId`, `currentJobId`, `name`, `tags`, `status`, paths). No schema change (schema is frozen). `JobsService.refresh` writes through on success; on cold start or a failed refresh it hydrates `finished` from the bucket and sets `isOffline`, never wiping rows on failure.
2. **Private detail cache.** On `getGuide` success write the pose row; on failure fall back to the row. Reuses the same bucket.
3. **Image placement.**
   - Community downloaded art: stays in Kingfisher (Caches). It is re-downloadable and the 200 MB / 30 day ceiling already exists.
   - User-created poses: iOS may purge Caches under storage pressure, which would break "my poses must show offline". Keep a small downsampled copy (hero ≤ drawn width, overlay at `FullScreenImageTarget` size) in Application Support, per account, excluded from backup, with its own ceiling (proposal: 50 MB or 30 poses, oldest-viewed first). Skeleton original (~2688×3584, 4.8 MB) is never stored or shown at full size.
4. **Make "loaded" mean offline-ready.** When a community detail opens online, prefetch the hero, overlay and viewer sizes (same processors the camera uses). Fix `cachedOutlineExists` to probe with the processor key (`AppImage.isCached(url, points:)`).
5. **Lists use downsampled copies.** Grid/Created rows keep the existing `AppImage.downsample` processors; check `JobRowView` uses `downsample(squarePoints:)` so only the small entry is kept on disk.
6. **Offline states (copy needs product sign-off).** Created offline with no rows: "You're offline. Your created poses will appear when you reconnect." instead of "Nothing finished yet". Never-opened community pose: show the cached grid thumbnail as placeholder plus an offline note on detail; in camera show an offline chip instead of the bare stick figure; viewer keeps its error but says offline.
7. **Camera picker: Created scope** only if product wants private poses in the picker; otherwise out of scope (flag to TL).
8. **SessionScope.** Extend `clearSavedState` (or a sibling in the same reset fan-out) to delete `cache:created` rows and the Application Support folder for the old account, under the existing `sessionEpoch` write guard so an in-flight refresh cannot repopulate.

## 7. Proposed test cases

User cases (`docs/qa/test-cases/offline-poses.md`, new file, IDs TC-OFF-xxx):

- TC-OFF-001 Opened community pose shows in detail + camera overlay + viewer after cold relaunch offline.
- TC-OFF-002 Never-opened community pose offline: clear offline state in detail, camera and viewer; no spinner, no generic error.
- TC-OFF-003 Created list shows finished jobs after cold relaunch offline, with the offline banner and no "Nothing finished yet".
- TC-OFF-004 Private pose opens from Created offline (image + skeleton) and "Try this pose" reaches the camera overlay.
- TC-OFF-005 Offline with no created poses ever: the offline empty copy, not "Nothing finished yet".
- TC-OFF-006 Sign out then sign in as account B offline-capable: A's created poses are gone from list, detail and disk.
- TC-OFF-007 Account switch while a refresh is in flight does not repopulate A's rows.
- TC-OFF-008 Cache ceiling: browsing past the budget evicts oldest; recently opened poses survive.
- TC-OFF-009 Offline cold launch keeps Created/Saved tabs (cached AppConfig, no launch-arg override).

Unit cases:

- `PoseCatalogCacheStore`: created bucket round-trip; `clearSavedState` removes created rows only for the old account; epoch guard blocks a stale write.
- `JobsService`: cold hydrate from cache when `listMyExtractJobs` throws; refresh failure keeps rows; offline + empty → offline empty state; session change clears memory and bucket.
- Private detail loader: success writes cache, failure falls back to cache, no cache → offline error.
- `CatalogueCameraLastPoseResolver.cachedOutlineExists` finds an entry stored with the downsample processor.
- Prefetch on detail open fills hero + overlay + viewer keys.
- Created-art store: ceiling eviction (size and count), excluded from backup, per-account path.
- `AppConfigService`: cached payload applied at first paint with the fetch failing.
- `AppImage.downsample` output dimensions for list sizes stay ≤ 2× drawn points.

Maestro offline (feasible, needs one debug hook): host-level network cutting is not available to flows. Proposal: extend the existing debug launch args (`-AIPoseSavedOfflineFixture` precedent) with an offline fixture that fails API calls and sets Kingfisher `.onlyFromCache`, compiled out of Release. Flow: warm online launch → terminate → relaunch with fixture, no `clearState` → assert TC-OFF-001/003/004. Alternative without app change: the proxy used here, but it is not repo-owned and not CI-safe.

## 8. Findings TL should decide

- Private poses in the camera picker: in scope or not (design item 7).
- Application Support ceiling numbers and offline copy (items 3, 6).
- The Maestro offline debug fixture (new launch arg).
- Evidence PNGs are 25 MB; do not commit them as-is.
- Process: AppConfig answer is code-read plus launch-arg-forced observation (section 5); `/tmp/dd-shared-2` was already gone when I went to delete it.
