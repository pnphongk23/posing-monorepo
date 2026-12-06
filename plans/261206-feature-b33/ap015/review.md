# AP-015 — Review độc lập

Phạm vi: `git diff 3b5cd44e..775c65fd` (nhánh `fix/ap015-offline-banner`): `JobsService.swift`, `JobsServiceTests.swift`, `extract-jobs.md`, flow `TC-EXT-010`. Các flow Maestro Dev đang sửa (`maestro/subflows/ext-launch.yaml`, TC-EXT-001/005/008) không thuộc phạm vi này.

## Verdict: **APPROVED** (không có BLOCKER/MAJOR, còn 5 MINOR nên xử lý hoặc ghi nợ)

Fix đánh đúng lỗi có thật trong code: trước đây `catch is URLError` coi mọi lỗi, kể cả `URLError(.cancelled)`, là offline. Lúc mở app có tới 4 refresh chồng nhau (`.task` ở CreateHomeScreen:127, `startPolling` ở :131, scenePhase `.active` ở :133, `.signedIn` ở JobsService:278). `.task` hoặc poll loop bị huỷ là đủ để bật banner. Offline thật vẫn giữ nguyên: `-1009` báo ngay sau 1 request, `-1005` lỗi 2 lần liên tiếp cũng báo, rows cache vẫn còn. Test được thêm kiểm hành vi thật qua `URLSession` + `URLProtocol`: huỷ thật một Task đang chờ trên wire, đếm số request, kiểm `isOffline`, rows và `loadState`. Không phải test chỉ kiểm hình dạng mock.

## Kiểm (1) Nguyên nhân và các đường còn lại làm `isOffline = true`

- `isOffline` chỉ được set `true` ở một chỗ: `JobsService.swift:353`. Hiện chỗ này chỉ chạy khi có URLError không phải `.cancelled`, Task chưa bị huỷ, và (nếu là `-1005`/`-1001`) đã lỗi thêm một lần nữa.
- `watchJob` (`JobsService.swift:435-486`) chỉ yield `.offline` cho `AddPoseScreen` (state cục bộ), **không** ghi `isOffline`. Sau `onTermination`, yield thành no-op, nên không lọt ra banner Create.
- Ba đường scenePhase `.active`, `.signedIn` và `submit` đều dùng `Task {}` không cấu trúc (không bị huỷ theo view) và đi qua cùng `refresh()`. Không còn đường riêng nào khác.
- Polling: `cancelPolling()` huỷ Task → URLSession ném `.cancelled` → nay bị bỏ qua (`:349`). Trước đây chính đường này bật banner trên cả Create lẫn Library › Created mỗi khi rời màn.
- 401 → `SessionBoundary.refresh` chạy trong `Task {}` riêng (`SessionBoundary.swift:115`), nên việc huỷ caller không huỷ được request refresh token. Không có đường "huỷ → đăng xuất".
- Rủi ro còn lại (theo thiết kế, chấp nhận được): `-1009`, `cannotFindHost`, `cannotConnectToHost`, `secureConnectionFailed` xuất hiện thoáng qua lúc app vừa vào foreground vẫn bật banner ngay. Banner tự tắt ở lần poll thành công kế tiếp (≤5 s khi Create/Library đang mở).

## Kiểm (2) Concurrency / MainActor

- `refreshesInFlight` cân bằng: chỉ `+= 1` sau guard `scope.isValid` cuối cùng (`:309-313`). `defer` nằm ở scope hàm nên chạy trên mọi `return` phía sau, gồm 4 guard `scope.isValid` trong các nhánh catch và nhánh restore. `refresh()` không throw. Các `return` trước dòng 312 không tăng counter. Mọi truy cập đều trên MainActor.
- Retry (`:377-384`) tôn trọng session ticket: ticket hết hạn thì ném lại lỗi cũ, nhánh ngoài `:346` gặp guard và return, không ghi `isOffline`. Retry cũng tôn trọng cancel: `where !Task.isCancelled`. Nếu bị huỷ trong lúc retry, URLSession ném `.cancelled` và nhánh `:349` xử lý.
- Có một trường hợp kẹt `.loading` → MINOR-1.

## Kiểm (3) Chất lượng test (gỡ fix → phải fail)

Đối chiếu `red.log` với logic (tôi **không** chạy lại `ios-verify.sh`: Dev đang sửa Maestro trên worktree/sim, và `green.log` đã có 510 test pass, 0 fail trên code fix ở fc10f0f5. 775c65fd chỉ là docs):
- Gỡ toàn bộ nhánh cancel → `testCancelledRefreshKeepsRows…`, `testCancelledFirstRefresh…`, `testCancellingARefreshOnTheWire…` fail (red.log ở 005f3819, đúng lý do `XCTAssertFalse(isOffline)`).
- Gỡ retry → `testConnectionLostOnce…`, `testTimedOutOnce…`, `testConnectionLostTwice…` fail (red.log ở 8481bf15, đếm `calls`).
- Restore vô điều kiện → `testCancelledRefreshDoesNotRevertAnOverlappingRefreshThatLoaded` fail (red.log ở 2bc3a375: `"loading" != "loaded"`).
- `testNotConnectedIsOfflineAfterASingleRequest` và `testOfflineStaysWhenLaterRefreshIsCancelled` pass cả trước fix. Đây là hai test chặn sửa quá tay (nuốt offline thật), đúng mục đích.
- Lỗ hổng → MINOR-2, MINOR-5.

## Kiểm (4) Hồi quy Jobs / Library › Created, polling

- `JobsScreen` dùng `isOffline` cho banner `jobs.offline.banner` và trạng thái "waiting for connection" trên từng row (`JobsScreen.swift:117, 332`). Fix có lợi cho màn này vì rời Library không còn bật banner giả.
- `isFirstLoad` (`JobsScreen.swift:321-324`) và `CreateHomeState.resolve` (`CreateHomeScreen.swift:21-25`) đọc `.loading`. Sau khi huỷ, state được trả về giá trị trước đó thay vì `.loaded` như cũ. Tài khoản rỗng có thể quay lại `.idle` (skeleton) cho tới refresh kế, chấp nhận được vì poll chạy ngay khi màn hiện.
- Poll loop vẫn tuần tự. Retry làm một vòng poll dài thêm, nhưng các vòng không chồng nhau → xem MINOR-3.
- Các bộ test affected (JobsScreenModelTests, JobsServiceSessionTests, CreateHomeStateTests, JobsSnapshotTests…) đều pass theo `green.log`.

## Phát hiện

### BLOCKER
Không có.

### MAJOR
Không có.

### MINOR-1 — Hai refresh chồng nhau cùng bị huỷ có thể để `loadState` kẹt `.loading`
`JobsService.swift:311` (snapshot) + `:368-371` (`restoreLoadState`).
Kịch bản: lúc mở app, refresh A (`.task`) chụp snapshot `.idle` rồi set `.loading`. Refresh B (poll) bắt đầu khi A còn trên wire nên chụp snapshot **`.loading`**. Người dùng chuyển tab: `.task` bị huỷ, `stopPolling` huỷ poll. A về trước: `refreshesInFlight == 2` → bỏ qua. B về sau: `refreshesInFlight == 1`, `loadState == .loading` → restore snapshot của B là `.loading`. Kết quả: `.loading` ở lại mà không còn refresh nào chạy. Màn tiếp theo hiện ra nếu rows rỗng sẽ thấy skeleton cho tới refresh kế (Create/Library tự refresh khi `onAppear`, nên trên màn hình chỉ thấy ≤5 s, nhưng state model sai). Code trước fix không bao giờ kẹt `.loading`.
Đề xuất: không chụp `.loading` làm snapshot. Giữ `lastSettledLoadState` (giá trị không phải `.loading` cuối cùng do một refresh hoàn tất ghi), restore về giá trị đó khi `refreshesInFlight == 1`. Thêm test: A, B cùng giữ trên wire → huỷ A → huỷ B → `loadState != .loading`.

### MINOR-2 — Guard `refreshesInFlight == 1` chưa có test nào fail khi bị gỡ
`JobsServiceTests.swift:647` (`testCancelledRefreshDoesNotRevertAnOverlappingRefreshThatLoaded`).
Test này cho A xong (`.loaded`) **trước** rồi mới huỷ B, nên chỉ riêng `loadState == .loading` đã đủ chặn. Gỡ hẳn counter (`refreshesInFlight`) thì test vẫn pass. Kịch bản counter thực sự bảo vệ là huỷ A trong khi B còn trên wire: không có counter, `loadState` về `.idle`/`.loaded`, `isFirstLoad` của Jobs tắt skeleton và hiện empty state giả cho tới khi B về. Kịch bản này chưa được test.
Đề xuất: thêm test "huỷ A khi B còn treo → `loadState == .loading`; trả lời B → `.loaded`".

### MINOR-3 — Retry `-1001` làm banner offline thật chậm gấp đôi (~120 s) và chặn poll
`JobsService.swift:380-387`; `APIClient.swift:12` (`URLSession.shared`, timeout mặc định 60 s).
Kịch bản: mạng "treo" (Wi-Fi captive portal, sóng yếu, server không trả lời). Lần đầu chờ đủ 60 s → `-1001`, retry ngay chờ thêm 60 s → mới bật banner, tổng ~120 s. Suốt thời gian đó `loadState == .loading` và poll loop đứng. Comment nói `-1001` là "radio wakes", nhưng 60 s timeout không phải radio thức dậy. Không gây banner giả, chỉ làm chậm banner thật.
Đề xuất: chỉ retry `-1005` (lý do keep-alive chết là xác đáng), hoặc cho lần retry `-1001` một timeout ngắn (vd 10 s). Nếu giữ nguyên thì ghi rõ trade-off trong TC.

### MINOR-4 — Chưa tái hiện được nguyên nhân trên sim/thiết bị; TC-EXT-010 chưa từng đỏ
`plans/261206-feature-b33/ap015/sim-online-launch.log`; `maestro/flows/TC-EXT-010-create-no-offline-banner.yaml`.
Log sim lúc mở app online cho thấy mọi refresh đều `cancelled=0 … OK`, không có lần huỷ nào. Không có log Maestro đỏ của TC-EXT-010 trên build cũ. Như vậy H1/H2 được chứng minh là **lỗi code có thật** (unit red), nhưng **chưa chứng minh** đó chính là thứ người dùng thấy. TC-EXT-010 hiện chỉ là smoke guard, không phải regression proof.
Đề xuất: trước khi đóng AP-015, kiểm trên TestFlight 33 với thiết bị thật: mở app cold, background ~1 phút rồi foreground, chuyển tab Create ↔ Library nhanh. Ghi kết quả vào plan. Trong `extract-jobs.md`, đổi ghi chú automated của TC-EXT-010 cho đúng: e2e là smoke, phần chứng minh nằm ở unit.

### MINOR-5 — Vài nhánh mới không có test
- `catch is CancellationError` (`JobsService.swift:356-358`): không test nào ném `CancellationError`. Gỡ nhánh này thì lỗi rơi vào `.failed`, không test nào bắt được.
- Vế `|| Task.isCancelled` (`:349`) khi mã lỗi khác `.cancelled`: chưa có test.
- Guard ticket/cancel trong retry (`:380-381`): chưa có test cho trường hợp đổi session giữa hai lần thử. Có thể dùng `onRequestHeld` sẵn có + `resetForSessionChange(.signedOut)` để test.
Rủi ro thấp; nên bổ sung nếu sửa MINOR-1/2.

## Ngoài phạm vi (ghi nhận, không chặn)
- `SessionBoundary.performRefresh` (`SessionBoundary.swift:131-133`) gọi `clearForUnauthorized()` khi request refresh token lỗi **mạng** (`refreshSession` trả `nil` cho mọi lỗi, `APIClient.swift:94-101`). Mở app offline/`-1005` đúng lúc access token hết hạn sẽ đăng xuất người dùng. Không liên quan banner, nên tách ticket riêng.
- Ở `maestro-green.log`, TC-EXT-001/005/008 fail ở `poses.open-search`. Đây là phần Dev đang sửa, không đánh giá ở đây.

## TL disposition (b797e071)
- MINOR-1, MINOR-2: sửa trong cùng packet, có test red trước.
- MINOR-5: thêm test hồi quy.
- MINOR-3: chấp nhận. Retry -1001 có thể làm banner offline thật chậm tối đa ~120 s, đổi lại không báo offline nhầm khi radio đang dậy. Mất mạng chắc chắn (-1009…) vẫn hiện banner ngay.
- MINOR-4: đưa vào checklist cho chủ kiểm trên máy thật với TestFlight 33: mở app nhiều lần (cold start + quay lại từ nền) khi đang online → không thấy banner.
