# AP-013 — Review độc lập

Nhánh `feat/ap013-offline-poses`, diff `main(d605a5a5)...HEAD` (f5eddbe8 test, 2481bd36 feat, 4335dad6 test/evidence).
Reviewer chỉ đọc code (không build, không chạy sim). Mọi mục dưới đây đã đối chiếu với code. Đã xem 4 ảnh after-*.jpg; copy và trạng thái trên ảnh khớp copy PM.

## Verdict: CHANGES_REQUESTED

Không có BLOCKER. Có 4 MAJOR, mục nào cũng sửa được ít dòng. Phần lõi làm đúng: bucket created, epoch guard, list cold start offline, detail private có fallback, hiện overlay camera, trạng thái cho pose chưa mở. Chỗ còn hở: luồng phổ biến nhất của pose tự tạo không được giữ offline, art store vẫn có thể bị ghi muộn sau khi đăng xuất, mạng di động bị tải thừa, và test chưa phủ đúng lý do art store tồn tại.

## Kết luận theo 7 trọng tâm

1. **Nghiệp vụ / phân loại lỗi.** Lỗi HTTP 4xx/5xx do `APIClient.performRequest` ném ra là `PoseAPIError` (`Core/Network/APIClient.swift:72-84`). Lỗi kết nối là `URLError` thô từ `session.data`. `JobsService.refresh` chỉ dùng bản giữ trong nhánh `URLError` (`JobsService.swift:379`), còn `JobDetailPresenter.resolve` chỉ dùng trong `catch let error as URLError where isConnectivity`. Vậy lỗi server **không** bị bản cache che. Đạt. (Riêng MINOR-1: định nghĩa "connectivity" đang quá rộng.)
2. **An toàn theo tài khoản.** Bucket created có epoch guard nằm trong transaction (`PoseServiceAdapter.swift` `writeCreated`) và bị xoá ở cả hai nơi: `clearSavedState` (:685) và `JobsService.resetForSessionChange` (:297). Mutation trong green.log chứng minh được phần này. Không tìm thấy đường UI nào để B thấy pose của A. Art store **chưa đủ**: xem MAJOR-2.
3. **Hồi quy.** Logic AP-015 (cancel, `lastSettledLoadState`, `refreshesInFlight`) giữ nguyên, các test cũ chỉ đổi sang `JobsService.isolated` (không dùng DB thật, tốt). Có một khe nhỏ mới: MINOR-3. Key Kingfisher: prefetch dùng đúng processor của hero, camera (`FullScreenImageTarget.drawSize`, `.fit`) và viewer. `cachedOutlineExists` đã probe bằng processor key. Đạt. Prefetch có tải thừa: xem MAJOR-3.
4. **`Pose.status` / query Saved và Community.** Created ghi `unsavedStatus`. `cached()` và `cachedRows(in:)` lọc `ownerAccountId IN (community, saved)`, nên phần merge (~316/339) và `databasePoses` (~594) không thấy row created. Không query Saved hay Community nào bị sai. Ngoại lệ: `PoseRepository.count()` và `pose(id:)` không lọc bucket (MINOR-4).
5. **Chất lượng test.** Các test unit kiểm hành vi thật, dùng DB tạm theo UUID và URL Kingfisher theo UUID, nên không dùng chung trạng thái và không phụ thuộc thứ tự. Mutation thuyết phục, nhất là vòng max→min đã làm lộ test yếu và được sửa. Còn thiếu: MAJOR-4, MINOR-10.
6. **Giới hạn Dev tự nêu.** Thumbnail list Created không lưu bền: chấp nhận cho build 33 (MINOR-6). Trùng row community/saved: chấp nhận vì app không có UI publish pose tự tạo (MINOR-5). Hero hiện thumbnail cache kèm ghi chú: chấp nhận, nhưng ghi chú cũng hiện khi online lỗi (MINOR-2). "Kept guide cần skeleton path": **không chấp nhận như hiện tại**, vì luồng tạo xong rồi xem kết quả không bao giờ ghi skeleton path (MAJOR-1).
7. `CameraPickerSheetGeometryTests.testTheResultsFillThePanelBelowTheChips`: lỗi có sẵn trên main, không tính cho AP-013.

## MAJOR

### MAJOR-1 — Pose vừa tạo, xem ở màn kết quả, không được giữ offline
- `iosApp/Features/Jobs/AddPoseScreen.swift:1035-1036` (`loadGuide`). Sau khi job xong, màn kết quả gọi `getGuide` rồi push `PoseDetailScreen(isPrivate: true)` qua `hiddenDetailLink` (:626-640). Đường này **không** đi qua `JobDetailPresenter.keepingOffline`, nên không có `cacheCreatedGuide` và không có `CreatedPoseOffline.keep`.
- Kịch bản: người dùng tạo pose → xem kết quả → bấm "Try this pose" → tắt app. Sau đó offline, mở Library › Created → bấm vào pose. Row trong bucket chỉ có dữ liệu từ list (`skeletonUrl: ""`, `JobsService.swift` `keepFinishedPoses`), nên `resolve` trả `.failed("Available when you're back online.")` và màn hình hiện "Couldn't load this pose". Mục tiêu "pose do mình tạo vẫn hiện ở detail + dùng trong camera" chỉ đạt khi người dùng đã từng mở lại pose từ tab Created lúc online. TC-OFF-004 đi đúng con đường đó nên không bắt được lỗi.
- Sửa: trong `loadGuide`, sau khi `getGuide` thành công, gọi `PoseCatalogCacheStore.shared.cacheCreatedGuide(guide, epoch:)` (lấy epoch trước request) và `CreatedPoseOffline.keep(pose)`. Thêm unit test hoặc mở rộng TC-OFF-004 với nhánh "mở từ màn kết quả".

### MAJOR-2 — Art store bị ghi muộn sau khi đăng xuất, ảnh private của A ở lại trên đĩa
- `iosApp/Features/Poses/PoseOfflinePrefetch.swift:94-126` (`keep` → `persist`). Hàm tải ảnh gốc và skeleton bằng `URLSession` rồi `store.write` mà **không** kiểm epoch hay session. `CreatedPoseArtStore.removeAllAccounts` (`SessionScopeCoordinator.swift:124`) là hàm static, xoá thư mục ngoài lock của store (`CreatedPoseArtStore.swift:41-44` so với `write` ở :64).
- Kịch bản: A mở detail pose private (đang online, hai lượt tải đang chạy) → A đăng xuất hoặc xoá tài khoản → `handleSessionChange` xoá `created-art` → hai lượt tải xong → `store.write` tạo lại thư mục `created-art/<hash "signed-in">/<hash poseId>` với ảnh 1600 px của A. File này ở lại suốt session của B, cho tới lần đổi session sau, và còn chiếm suất trong trần 30 pose của B. TC-OFF-006 khẳng định "removed from disk", nhưng điều đó chỉ đúng khi không có lượt tải nào đang chạy. B không đọc được file qua UI (poseId khác), nên mức độ là MAJOR chứ không phải BLOCKER.
- "Một khoá account, xoá khi đổi session" chỉ đủ khi lệnh xoá luôn thắng lệnh ghi. Hiện tại thì không. Ngoài ra `testEachAccountHasItsOwnFolderAndNeverReadsAnothers` kiểm đường dẫn theo account id, trong khi production luôn dùng hằng `"signed-in"` (:87). Test này cho cảm giác an toàn không có thật.
- Sửa: chụp `PoseCatalogCacheStore.shared.beginAccountScopedOperation()` lúc `keep`, kiểm lại ngay trước `store.write`. Gọn hơn nữa: cho store giữ một generation mà `removeAll` tăng lên dưới cùng `lock`, và `write(..., generation:)` bỏ qua lệnh ghi cũ. Thêm unit test: bắt đầu ghi → removeAll → ghi xong → thư mục rỗng.

### MAJOR-3 — Prefetch và persist tải lại ảnh gốc nhiều lần, kể cả trên mạng di động
- `PosesFeature.swift:1571`: `.task` của mọi detail (community và private, kể cả khi `isUnavailable`) gọi `PoseOfflinePrefetch.prefetch`. `targets` (`PoseOfflinePrefetch.swift`) có 3 mục nhưng chỉ 2 URL: ảnh ở cỡ hero, ảnh ở cỡ fullscreen, skeleton ở cỡ fullscreen. `AppImage.load` (`Core/Image/AppImage.swift:143-153`) không bật `cacheOriginalImage` và vòng lặp chạy tuần tự, nên mỗi processor là một lần tải riêng. Lần đầu mở một detail community sẽ tải thêm ảnh gốc một lần nữa và tải skeleton gốc (plan ghi ~4,8 MB), dù người dùng không vào camera. Trước AP-013, skeleton chỉ được tải khi vào camera. `PoseOfflinePrefetchTests.testPrefetchLoadsEveryMissingTargetOnceAndLeavesThePoseReady` ghi đúng `loaded.count == 3`.
- Pose private còn bị thêm: `CreatedPoseOffline.persist` (:116-126) tải lại cả ảnh gốc lẫn skeleton gốc bằng `URLSession.shared` (không dùng chung với Kingfisher). Tính ra lần mở đầu tải ảnh gốc khoảng 3 lần và skeleton 2 lần.
- Không có chỗ nào phân biệt mạng di động hay Low Data Mode (grep `allowsExpensive|isExpensive|isConstrained`: 0 kết quả).
- Sửa (đề xuất, TL chọn): (a) bắt buộc: `persist` lấy bitmap đã xử lý từ `ImageCache.default` (entry fullscreen vừa prefetch) rồi encode, không tải lại. (b) Gắn `requestModifier` với `allowsExpensiveNetworkAccess = false` và `allowsConstrainedNetworkAccess = false` cho các request prefetch, hoặc chỉ prefetch skeleton. (c) Bỏ qua prefetch khi `isUnavailable`. Nếu PM chấp nhận chi phí data của (b) cho build 33 thì cần ghi rõ quyết định đó vào plan.

### MAJOR-4 — Test chưa chứng minh lý do art store tồn tại; TC-OFF-002 dùng `optional`
- Toàn bộ `CreatedPoseOffline` (`keep`, `restore`, `persist`) không có unit test nào. Không test nào kiểm kịch bản "Kingfisher bị xoá → mở detail private offline → `restore` nạp lại hero và overlay từ Application Support". Đó chính là lý do art store được thêm (diagnosis §6.3). TC-OFF-004 chạy khi Kingfisher vẫn còn nguyên, nên pass dù `restore` hay `persist` có hỏng.
- `maestro/flows/TC-OFF-002-community-unopened-offline.yaml:40-43`: `tapOn camera.originalPhoto` có `optional: true`, sau đó chỉ có `assertNotVisible: "Check your connection"`. Nếu nút không có hoặc tap trượt, bước viewer vẫn pass mà không kiểm gì. Bảng TC ghi bước viewer là "automated", nhưng chưa có bằng chứng.
- Sửa: bỏ `optional`, thêm `extendedWaitUntil visible id camera.reference.offline`. Thêm unit test cho `restore`: seed store, đảm bảo ImageCache rỗng, gọi `restore`, rồi `AppImage.isCached` cho cả 3 target. Thêm test cho `persist` với loader được inject: lấy từ cache, không gọi mạng.

## MINOR

1. **`OfflineFailure.isConnectivity(URLError)` = "mọi lỗi trừ `.cancelled`"** (`PoseOfflinePrefetch.swift:14`). TLS/cert (`.secureConnectionFailed`, `.serverCertificateUntrusted`), `.badServerResponse`, `.cannotParseResponse`, `.badURL` đều bị coi là offline. Với các lỗi này, detail private sẽ phục vụ bản giữ và camera, viewer sẽ ghi "Available when you're back online." Đề xuất: whitelist (`notConnectedToInternet, networkConnectionLost, cannotConnectToHost, cannotFindHost, timedOut, dataNotAllowed, internationalRoamingOff, callIsActive`), khớp với `testEveryConnectivityFailureCountsAsOffline`.
2. **Ghi chú offline hiện cho mọi lỗi tải ảnh, kể cả khi online.** `PosesFeature.swift:1796` `.onFailure { _ in heroDidFail = true }` → `offlineNote` (:1580). `CameraCanvas.swift:323` `.onFailureView { outlineMissingStandIn }`. Kịch bản: online, ảnh 404 hoặc file hỏng → "Available when you're back online." Viewer thì đã phân biệt bằng `failureIsOffline`. Đề xuất: dùng cùng `OfflineFailure.isConnectivity(error)` cho hero và overlay.
3. **Khe mới với `restoreLoadState` của AP-015.** `JobsService.swift:356`: `await keepFinishedPoses` chạy sau khi đã đặt `loadState = .loaded` nhưng trước `defer { refreshesInFlight -= 1 }` (:333). Nếu refresh B bắt đầu (`.loading`, in-flight = 2) rồi bị huỷ trong lúc A đang ghi DB, `restoreLoadState` sẽ thoát vì `refreshesInFlight == 2`, và `loadState` kẹt ở `.loading` tới lượt poll sau. Trước AP-013, sau `.loaded` không có điểm `await` nào. Đề xuất: giảm `refreshesInFlight` trước khi ghi cache, hoặc đẩy việc ghi sang `Task {}` (epoch guard vẫn bảo vệ).
4. **`PoseRepository.count()` / `pose(id:)` giờ thấy cả row created** (`DatabaseRepositories.swift:81,87`). `CatalogueCameraLastPoseResolver.isResolvable` (`CameraEntry.swift:222-224`) hiểu "catalogue có row" là nguồn sự thật. Nếu catalogue chỉ có row created (community trống), last pose community sẽ bị loại dù outline đã cache. Hiếm gặp. Đề xuất: `count()` lọc theo bucket community/saved.
5. **Trùng poseId giữa created và community/saved.** `writeCreated` bỏ qua row đã thuộc community/saved (`PoseServiceAdapter.swift:1212`). Theo chiều ngược lại, merge community `save` đè lên row created (`cachedRows` không thấy row created nên `current == nil`). Pose đó biến mất khỏi Created khi offline và mất fallback detail. App không có UI publish pose tự tạo, nên chấp nhận cho build 33.
6. **Thumbnail list Created không lưu bền.** `CreatedPoseArtStore.Kind.thumbnail` (:14) chưa bao giờ được ghi. Sau khi iOS xoá Caches, list offline vẫn còn tên nhưng mất ảnh. Chấp nhận cho build 33. Nên xoá case thừa hoặc ghi thumbnail cùng lúc với `keepFinishedPoses`.
7. **`persist` và `restore` chạy trên MainActor** (`CreatedPoseOffline` là `@MainActor`). Decode và downsample skeleton gốc (`CGImageSourceCreateThumbnailAtIndex`), encode PNG, ghi file, và `UIImage(data:)` trong `restore` đều chạy trên main thread. Đề xuất: đưa encode và I/O ra `Task.detached`.
8. **Bucket created không gắn account.** Tính đúng chỉ dựa vào việc `clearSavedState` thành công (catch rỗng "best effort", :687). Nếu lần clear lỗi và refresh đầu tiên của B ném `URLError`, `restoreKeptPoses` sẽ hiện row của A cho B. Hiếm gặp. Đề xuất (schema đóng băng): lưu hash account vào UserDefaults lúc ghi và kiểm lại trước khi restore.
9. **Kingfisher vẫn giữ ảnh private của A sau khi đăng xuất** (hero có từ trước AP-013; AP-013 thêm cỡ fullscreen và `restore`). B không với tới được qua UI. Ghi nhận để PM biết, không bắt sửa cho build 33.
10. **Lỗ hổng test khác:** (a) chưa có test JobsService cho cold start + 4xx/5xx **không** restore bản giữ (yêu cầu "không che lỗi server" mới chỉ được code bảo đảm). (b) `testOfflineWithNothingKeptLeadsToTheOfflineEmptyCopy` chỉ so một hằng chuỗi, không kiểm nhánh `.finish where isOffline` của `JobsScreen`. (c) chưa có test cho trường hợp bản giữ thiếu skeleton thì trả `.failed`. (d) TC-OFF-001 dòng 64/72/84 dùng `assertNotVisible` ngay khi màn vừa hiện, nên có thể pass trước khi lỗi kịp hiển thị. Nên có id cho trạng thái thành công (ví dụ outline đã load) để assert dương. (e) TC-OFF-004 thiếu `assertNotVisible poseDetail.offlineNote` cho hero private.
11. **Copy lẫn lộn ở detail private chưa từng mở online:** tiêu đề "Couldn't load this pose" (`JobPoseDetailLoader.swift:27`) nằm trên thông điệp "Available when you're back online." kèm nút "Try again". Cần PM xác nhận.

## Đã kiểm và đạt (không cần sửa)
- Cold start offline có rows (`restoreKeptPoses`, kiểm `scope.isValid` sau khi đọc). Refresh lỗi giữ rows, giữ bucket. Offline không có rows thì hiện empty state offline.
- Epoch guard của `writeCreated` nằm trong transaction GRDB. Thứ tự clear → ghi an toàn theo cả hai chiều (GRDB tuần tự hoá các lệnh ghi).
- Fixture `-AIPoseOfflineFixture` chỉ có trong `#if DEBUG`. Thứ tự launch đúng: `AppImage.configure()` (gán `defaultOptions`) chạy trước lần đầu chạm `AppConfig.shared` (`AppDelegate.swift:19` so với `:27`), nên `.onlyFromCache` không bị ghi đè.
- Tất cả TC-OFF-001..004 đều ghim cờ (`AIPoseExtractPoseEnabled`, `AIPoseAccountsEnabled`) qua `offline-relaunch.yaml` và lúc launch. Tap Explore là bắt buộc.
- Ảnh after-*.jpg: banner "You're offline. Showing poses saved on this device.", detail private có ảnh, overlay camera có skeleton, viewer pose chưa mở ghi "Available when you're back online."

## TL disposition (2026-12-06)
- Sửa trong vòng này: MAJOR-1..4; MINOR-1, 2, 3, 4, 6, 7, 10 (a/c/e; d nếu có id dương sẵn).
- MAJOR-3(b), PM chốt: prefetch offline chỉ chạy trên Wi-Fi (`allowsExpensiveNetworkAccess=false`, `allowsConstrainedNetworkAccess=false`). Đưa vào checklist thiết bị cho chủ: "Wi-Fi: đủ ảnh + skeleton; chỉ 4G: chỉ ảnh hero, skeleton chỉ có khi đã vào camera lúc online".
- MINOR-11, PM chốt copy: tiêu đề "You're offline", giữ dòng "Available when you're back online." và nút "Try again". TC/flow cập nhật theo TDD.
- Chấp nhận cho build 33: MINOR-5 (trùng poseId created với community/saved), MINOR-6 phần thumbnail Created không lưu bền (xoá case thừa).

## Deferred (PM đưa vào backlog, không sửa ở build 33)
- MINOR-9: Kingfisher vẫn giữ ảnh private của tài khoản A sau khi đăng xuất (hero đã có từ trước AP-013; AP-013 thêm cỡ fullscreen). B không xem được qua UI. Hướng sửa: xoá các entry Kingfisher của pose private khi đổi session, hoặc dùng cache namespace riêng cho ảnh private.
- MINOR-8: bucket created chưa gắn account. Tính đúng chỉ dựa vào việc `clearSavedState` thành công. Hướng sửa (schema đang đóng băng): lưu hash account vào UserDefaults lúc ghi, kiểm lại trước `restoreKeptPoses`.

## Maestro (device, HEAD 7f5bd0ea)

Chủ quyết định không đổi mật khẩu QA, nên các flow e2e của AP-013 đã chạy thật (env nạp qua file, không in giá trị). Mỗi flow một lần `run.sh`, cài lại app trước mỗi flow. Log: `maestro-logs/`.

| Flow | Kết quả | Nguyên nhân / ghi chú |
|---|---|---|
| TC-OFF-003 | PASS | maestro-logs/TC-OFF-003-created-list-offline.log |
| TC-OFF-004 | PASS | maestro-logs/TC-OFF-004-created-detail-offline.log |
| TC-OFF-010 | PASS | maestro-logs/TC-OFF-010-created-never-opened-offline.log |
| TC-PAY-001 | PASS | trước đó đỏ vì build thiếu key RevenueCat; có key thì xanh |
| TC-PAY-024 | PASS | như trên |
| TC-PAY-026 | PASS | như trên |
| TC-CAM-015 | PASS sau merge main | đỏ trước merge: id cũ, main đã sửa flow (7c3e9c57) |
| TC-CAM-016 | PASS sau merge main | như trên |
| TC-CAM-032 | PASS sau merge main | như trên |
| TC-CAM-014 | FAIL solo | `camera.poseGuide` vẫn hiện sau khi chạm "Show guide": ảnh lỗi cho thấy công tắc vẫn bật. AP-013 không đụng `isPoseGuideVisible`, `CameraGuideAdjust`, `CameraFeature`; flow mới ở main (395b8575). Chưa so với bản main chạy thật. |
| TC-SAV-001 | FAIL solo | `poses.header.saved` không tìm thấy; id này không có trong mã app ở nhánh nào, flow giống main; AP-013 chỉ đổi `.task` và ghi chú hero của Poses |

Các flow e2e khác ngoài AP-013 (TC-EXT-*, TC-PAY-023/025/030, TC-SAV-002/003/004/010, TC-SET-005) không chạy trong lượt này.

## Re-review (HEAD d32f42ee)

**Verdict: APPROVED.** Tất cả MAJOR và MINOR được giao đều đã sửa đúng nguyên nhân. Mỗi chỗ sửa đều có test bắt được hồi quy: mutation log đỏ khi bỏ chỗ sửa. Có 4 MINOR mới (R-a..R-d bên dưới), không chặn merge. Cơ sở: diff `4335dad6..HEAD`, `fix-round.log` (162 focused / 0 fail, 1345 affected / 0 fail; Maestro TC-OFF-001 và 002 PASS trên HEAD cuối), các `mutation-*.log`, `red-minor11.log`. Tôi chỉ đọc code: không build, không chạy sim.

### (1) Từng mục đã giao
| Mục | Sửa | Test bắt được |
|---|---|---|
| MAJOR-1 | Màn kết quả (`AddPoseScreen`) và card Create home (`CreateHomeScreen.loadPose`) đều đi qua `CreatedGuideLoader.loadAndKeep`. Loader lấy epoch trước request, rồi `cacheCreatedGuide`, rồi `keep`. | `testTheSharedLoaderTakesTheEpochBeforeTheRequest`, `…KeepsTheGuideAndMapsIt…`, `…PassesTheServersRefusalThrough`. Đường màn kết quả không có e2e (cần extraction thật); đã đưa vào checklist chủ trong offline-poses.md. Chấp nhận được. |
| MAJOR-2 | `CreatedPoseArtStore.generation` tăng trong `removeAll` dưới lock; `write(…, generation:)` kiểm lại dưới cùng lock. `SessionScopeCoordinator` gọi `CreatedPoseOffline.removeEverything()`. | `testAPersistThatBeganBeforeAWipeWritesNothing`; mutation-art-generation đỏ. |
| MAJOR-3 | Prefetch dùng `.cacheOriginalImage` + `.waitForCache` + `requestModifier`, nên `persist` chỉ đọc cache (memory/disk), không tải lại. | `testPrefetchFetchesEachPhotoOnce…` (2 request, không phải 3, cả hai không expensive/constrained), `testPersisting…MakesNoRequest`; mutation-wait-for-cache đỏ. |
| MAJOR-4 | Đã có test cho keep/restore/persist. TC-OFF-002 bỏ `optional`, chờ `camera.reference.offline`. | `testRestoreRefillsEverySize…WithoutTheNetwork`, `testRestoreLeavesWhatIsStillCachedAlone`, các test persist; `testTheDeviceCopyIsMadeBeforeTheDetailLeavesLoading` (presenter giờ `await didLoad`). |
| MINOR-1 | Whitelist `connectivityCodes`. | `testATlsOrBadReplyFailureIsAnErrorNotOffline` (TLS, cert, badServerResponse, badURL, cannotParse → `.failed`, không phục vụ bản giữ); có cả TLS nằm dưới KingfisherError. |
| MINOR-2 | Hero dùng `heroFailedOffline`; camera dùng `GuideOutlineStatus`. Note chỉ hiện khi lỗi là lỗi kết nối. | Test status 404/processor/TLS → ẩn; mutation-camera-note đỏ. |
| MINOR-3 | `performRefresh()` trả `PendingKeep`; ghi cache sau khi `refreshesInFlight` đã giảm. | `testASlowCatalogueWriteNeverLeavesALaterCancelledRefreshLoading`; mutation-refresh-state đỏ. |
| MINOR-4 | `pose(id:)` và `count()` lọc `ownerAccountId != cache:created`. Cột là `NOT NULL` nên row cũ (`local-device`) không bị rơi. | Có test trong PoseCatalogCreatedBucketTests. |
| MINOR-6 | Bỏ `Kind.thumbnail`. | Không cần test (chỉ xoá code). |
| MINOR-7 | `restore` đọc file qua `Task.detached`; `persist` encode và downsample detached. | Có test hành vi; phần thread chỉ kiểm bằng đọc code. |
| MINOR-10 | (a) `testColdStartThatTheServerRefusesDoesNotRestoreKeptRows`. (c) `testAKeptGuideWithoutASkeletonIsNotShownOffline`. (e) TC-OFF-004 thêm `assertNotVisible poseDetail.offlineNote`. (d) chưa làm, theo disposition "nếu có id dương". | OK |
| MINOR-11 | `JobDetailCopy.failureTitle(for:)` → "You're offline" chỉ cho copy offline. Thêm TC-OFF-010. | `testTheFailureTitleSaysOfflineOnlyForTheOfflineCopy`; red-minor11 đỏ. |

### (2) Note offline của camera chỉ có Maestro phủ phần wiring view
Chấp nhận được. Unit test khoá logic phân loại (`GuideOutlineStatus`). Phần còn lại chỉ là `.onFailure` / `.onSuccess` của KFImage gán vào `@State`, và TC-OFF-002 (fixture, không cần tài khoản) chạy trên mỗi lần Maestro. Chính TC-OFF-002 đã bắt được lỗi wiring đầu tiên. Không yêu cầu snapshot/ViewInspector cho build 33. Xem thêm R-c.

### (3) `CreateHomeScreen.loadPose` và `AddPoseScreen.loadGuide` dùng chung loader
Rủi ro hồi quy thấp.
- `row.poseId` luôn là pose của job do user tạo.
- Lỗi vẫn ném lên y như trước (`actionMessage` hoặc trạng thái lỗi cũ), vì `load` không nuốt lỗi: refusal đi xuyên qua.
- Có thêm một lần ghi DB (epoch-guarded) và `keep`. `restore` có thể làm chậm một chút trước khi trả về, nhưng chỉ khi cache Kingfisher bị thiếu, và việc đọc file chạy detached.
- Chênh lệch duy nhất về tính đúng: R-a.

### (4) Prefetch chỉ chạy trên Wi-Fi, có `.waitForCache`
Đã xác minh. `requestModifier` tắt `allowsExpensiveNetworkAccess` và `allowsConstrainedNetworkAccess`; có `.waitForCache` và `.cacheOriginalImage`. Test kiểm cờ trên từng request. Trên 4G/Low Data, prefetch thất bại im lặng: ảnh vẫn hiện online qua KFImage thường, chỉ không có bản offline. Hệ quả nằm ở R-d.

### MINOR mới (không chặn)
- **R-a. `loadAndKeep` lấy generation của art store sau khi fetch xong.** Code: `CreatedGuideCaching.swift:43` gọi `keep`, và `keep` đọc `store.generation` ở `PoseOfflinePrefetch.swift:176`. Kịch bản: user A mở pose từ màn kết quả hoặc Create home, rồi đăng xuất trong lúc `getGuide` đang chạy. `removeAll` chạy trước, nên `keep` lấy generation mới, và art của A được ghi vào store sau khi đã wipe. DB không bị ảnh hưởng (epoch guard), và B không với tới được qua UI vì không có row. Cùng loại với MAJOR-2 nhưng hẹp hơn nhiều. Sửa: lấy `store.generation` trước `fetch` rồi truyền vào `keep`.
- **R-b. `.cacheOriginalImage` áp cho mọi target, kể cả guide.** Bản gốc ảnh và skeleton (~vài MB mỗi pose) giờ nằm trong cache Kingfisher, cạnh các bản đã xử lý. Cache đầy nhanh hơn, nên pose offline-ready khác bị đẩy ra sớm hơn. Sửa: chỉ dùng `.cacheOriginalImage` cho URL ảnh, vì ảnh có nhiều cỡ dùng chung; guide chỉ có một target.
- **R-c. `GuideOutlineStatus` không reset theo URL.** Đổi pose trong camera khi pose trước đang hiện note: note cũ có thể còn hiện trong lúc pose mới tải, hoặc hiện mãi nếu pose mới có `cameraGuideURL == nil` (không có KFImage để gọi `onSuccess`). Sửa: lưu URL vào status, hoặc `.onChange(of: guideURL) { outline = .init() }`.
- **R-d. Pose private mở trên 4G sẽ không có art bền**, vì prefetch bị chặn nên `persist` không có gì trong cache để cắt. Điều này khớp với quyết định Wi-Fi của PM. Nên ghi thêm vào checklist thiết bị: "pose tự tạo chỉ mở trên 4G sẽ không có ảnh khi offline".

### Còn chờ
Maestro TC-OFF-003, 004, 010 chờ credential rotation (PM duyệt merge trong lúc chờ). TC-OFF-010 và dòng thêm vào TC-OFF-004 tôi đã đọc và thấy đúng ý, nhưng chưa có lần chạy nào chứng minh.

## Deferred (re-review follow-up)

- R-b: `.cacheOriginalImage` for the camera/viewer outline (guide) load: not done this round; a second size of the guide is fetched again by the view's own load. Revisit after build 33.
