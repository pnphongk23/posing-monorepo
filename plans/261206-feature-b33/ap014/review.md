# AP-014 review (Reviewer Opus)

Phạm vi: `git diff main..HEAD` (12 commit, 03559322..e9ee267c), design.md, green.log, ảnh trong `ap014/` và `maestro/*.png`.
Chỉ đọc: không build, không sim. Kết luận dựa trên đọc code, test và server route trong repo.

## Verdict: CHANGES_REQUESTED

Thuật toán gộp đúng ở các điểm chính: chỉ PUT, xoá local sau 2xx, lỗi mạng/5xx/401 thì dừng và giữ pose, ghi atomic,
store là actor nên ghi tuần tự, app bị kill giữa chừng thì lần sau PUT lại (idempotent), không đổi server.
Còn 3 MAJOR phải sửa trước khi merge. Cả 3 sửa nhanh, mỗi cái 1 test.

Không có BLOCKER.

## MAJOR

### M1. 404 "Route not found" của server có cùng code `NOT_FOUND` → merge xoá pose khách (mất dữ liệu)
- `mobile/iosApp/iosApp/Features/Poses/GuestSavedStore.swift:174` bắt `PoseAPIError.code == "NOT_FOUND"` rồi xoá.
- Catch-all của server `web/services/pose-extract-server/src/app.ts:378-385` trả
  `404 {error:{code:"NOT_FOUND", message:"Route not found"}}`. `APIClient` (`Core/Network/APIClient.swift:73-79`) đọc envelope
  này thành `code == "NOT_FOUND"`, giống hệt NOT_FOUND của saved route (`savedRoutes.ts:31`, message "Pose not found").
- Kịch bản: app trỏ tới một server/instance mà `/api/me/saved` chưa được mount (`app.ts:249` chỉ mount khi có `savedStore`),
  hoặc base path lệch (debug `-AIPoseAPIBaseURL`, staging, rollback) → mọi PUT trả catch-all → merge xoá **toàn bộ** pose khách,
  im lặng, không khôi phục được. Design ghi rõ "route không tồn tại = lỗi tạm, giữ", nhưng code không phân biệt được.
  Với prod hiện tại (`index.ts:36` luôn tạo `SavedStore`) xác suất thấp, nhưng nó phá đúng invariant "không mất pose nào" mà PM đã chốt.
- Đề xuất: chỉ drop khi `code == "NOT_FOUND"` và message khác `"Route not found"` (hoặc bằng `"Pose not found"`).
  Không cần đổi server. Có thể thêm chốt an toàn: một run mà mọi PUT đều NOT_FOUND (≥2) thì dừng, không drop.
- Test: `GuestSavedMergeTests`: `PoseAPIError(code: "NOT_FOUND", message: "Route not found")` → local còn `["a","b"]`, `dropped == 0`.
  Tốt hơn nữa: một test qua `APIClient` thật với `URLProtocol` stub trả đúng body catch-all, để khoá cả bước parse envelope
  (test hiện tại `testForeignNotFoundIsTransientAndKeepsThePose` dùng code `"404"`, không phủ trường hợp này).

### M2. Merge xong trong lúc list đang `.loading` thì không reload (TC-SAV-028 hỏng đúng ở mạng chậm)
- `mobile/iosApp/iosApp/Features/Poses/PosesFeature.swift:300`: `if case .loading = self.state { return }`.
- Kịch bản: đăng nhập, mạng chậm. `settleBeforeRead` hết 3 s → read gọi `GET /api/me/saved` (state vẫn `.loading`).
  PUT của A xong trong lúc GET còn bay → `guestSavedMerged` tới khi `.loading` → bị bỏ qua. Nếu GET đã được server xử lý
  trước khi PUT commit thì list thiếu A và không reload lại. A vẫn nằm trên server (không mất), nhưng màn Saved thiếu A
  cho tới lần đọc sau. TC-SAV-028 hứa "merge xong sau đó thì list reload và có A". Đây đúng là kịch bản mạng chậm mà TC nhắm tới.
- Guard này không cần: `load()` đã tự thay read cũ bằng `listGeneration` (`PosesFeature.swift:383-395`).
- Đề xuất: bỏ guard (gọi `load()` luôn), hoặc đặt cờ `reloadAfterCurrentLoad` rồi chạy khi read hiện tại xong.
- Test: service có GET bị giữ. `load()` → post `.guestSavedMerged` khi state `.loading` → nhả GET (trả `["b"]`)
  → expect lần `posesPage` thứ 2 và state có `["a","b"]`. Test hiện tại `testModelReadsAgainWhenTheMergeFinishesLater`
  (`PoseSessionBookmarkTests.swift:203`) chỉ post khi model đang idle/loaded nên không bắt được lỗi này.

### M3. Camera picker chip Saved kẹt spinner khi session đổi lúc sheet đang mở (regression)
- `mobile/iosApp/iosApp/Features/Camera/CameraFeature.swift:2620-2626` + `2681-2689`. Trước AP-014, đổi session thì
  `savedStage` đổi `.list` ↔ `.signInRequired`, nên key `.task(id:)` đổi và list load lại. Giờ `SavedSurfaceStage.resolve`
  (`PosesFeature.swift`, diff) luôn trả `.list`, nên key luôn là `"saved-list"`. `onChange(of: session.isSignedIn)` gọi
  `savedPoses.reset()` → state `.idle` → presentation `.loading`, nhưng task không chạy lại → spinner vĩnh viễn.
- Kịch bản thật: user đã đăng nhập nhưng refresh token hết hạn. Mở picker › Saved → read 401 → refresh fail →
  `clearForUnauthorized()` → `isSignedIn` false → reset huỷ load đang chạy → chip quay mãi. Trước đây user thấy panel sign-in;
  đúng ra giờ phải thấy list khách.
- Đề xuất: cho `session.isSignedIn` vào `savedScopeTaskKey` (ví dụ `"saved-list-\(session.isSignedIn)"`), hoặc load lại
  ngay trong `onChange` khi scope đang là `.saved`.
- Test: tách key ra hàm thuần (giống `CameraSavedScopePresentation`) rồi assert key khác nhau giữa guest và signed-in.
  Hoặc test model: `reset()` lúc load đang bay rồi trigger lại → state về `.loaded`.

## MINOR

1. **Gộp trùng phiên A→B dùng chung task cũ** (`GuestSavedStore.swift:149`). Merge của A đang bay thì B đăng nhập:
   `run()` của B nhận lại task của A, task này dừng sau PUT hiện tại vì generation đổi. Pose còn lại chưa lên B cho tới
   lần đọc Saved/All kế tiếp hoặc lần launch sau. Không mất dữ liệu. Đề xuất: `start()` lưu generation của task; caller
   khác generation thì chờ task cũ xong rồi chạy lại. Test: giữ PUT, bump generation, gọi `run()` lần 2 → pose còn lại được PUT.
2. **Xoá local sau PUT không kiểm tra lại generation** (`GuestSavedStore.swift:169-172`). PUT cho A đang bay, user sign-out,
   khách lưu lại đúng pose đó (`add` chèn bản mới), rồi PUT trả 2xx → `remove` xoá luôn bản khách vừa lưu. Cửa sổ hẹp.
   Đề xuất: chỉ remove khi `savedAt` của mục trong store khớp snapshot (thêm `remove(id:savedAt:)`). Test: dùng `afterPut`
   để re-add cùng id → store vẫn còn id đó.
3. **Unsave trên tài khoản bị merge "hồi sinh"** khi merge đang chờ retry: pose A còn trong store khách (do 5xx), user
   đăng nhập lưu A rồi bỏ lưu A trên tài khoản, lần đọc sau merge PUT A lại. Đề xuất: khi signed-in unsave/save một id
   thì `guest.remove(id:)` luôn (lúc đó tài khoản là nguồn đúng). Test trong `PoseSessionBookmarkTests`.
4. **`persist()` nuốt lỗi** (`GuestSavedStore.swift:88`): đầy disk thì UI báo đã lưu nhưng relaunch là mất. Ít nhất nên log;
   tốt hơn là `add` throw để `toggleSaved` báo lỗi như account save.
5. **Test cách ly session còn thiếu**: không test nào khoá guard `!(await hasSession())` trong `markingGuestSaves`
   (`PoseServiceAdapter.swift:950`). Bỏ guard đó thì user đã đăng nhập thấy pose khách (chưa gộp) như đã lưu trên catalogue,
   và lần bấm đầu sẽ gửi unsave cho pose không có trên tài khoản. Test: `hasSession: { true }`, store có `p2`,
   đọc `.community` → mọi `isSaved == false`. Tương tự, nên có test "đọc community không chờ merge" (`settleGuestMerge` route guard).
6. **Trigger merge trong `SessionScopeCoordinator` không có test** (`SessionScopeCoordinator.swift:61-70, 113-121`). Bỏ cả 2 dòng
   `mergeGuestSavesIfSignedIn()` thì suite vẫn xanh (vì đường đọc tự gộp). Đề xuất test với `mergeGuestSaves` inject:
   `.signedIn` → gọi 1 lần; `.signedOut` → không gọi; launch có session → gọi.
7. **`testSignedOutAfterAnAccountSaveShowsNoAccountPose`** (`PoseSessionBookmarkTests.swift:73`) trùng mutation với test #4
   (green.log đã tự nhận). Nó không test sign-out ở tầng model. Nên thay bằng: `PosesViewModel` + `SessionBoundary` thật
   + adapter có `guestStore`: signed-in list `["x"]` → `boundary.signOut()` → state rỗng/empty, không còn `x`.
8. **"Không nhân đôi" là tautology của fake** (`GuestSavedMergeTests.swift:59`): `FakeSavedServer` dùng `Set`, nên
   `accountListCount == 3` luôn đúng. Idempotency thật nằm ở server (`savedRoutes.test.ts` đã phủ). Test này chỉ chứng minh
   client không DELETE. Đổi tên hoặc assert `server.puts == ["a","b"]` (mỗi id PUT đúng 1 lần) cho đúng ý.
9. **Flow TC-SAV-019 không phân biệt "đã gộp" với "đã có sẵn"**: TC-SAV-023 lưu đúng pose đầu catalogue lên tài khoản E2E
   và không xoá, nên khi chạy 019 thì tài khoản đã có pose đó. Bước cuối (guest Saved trống sau sign-out) vẫn chứng minh store
   đã được dọn, nhưng không chứng minh pose lên tài khoản *nhờ* merge. Đề xuất: đầu flow bỏ lưu pose đó trên tài khoản
   (đăng nhập → unsave → sign-out), hoặc dùng pose thứ 2 mà 023 không đụng.
10. **Nháy UI khi đăng nhập ở màn Saved**: list khách → skeleton (≤3 s) → list tài khoản. Chấp nhận được và đúng design.
    Chỉ ghi để PM biết. Không cần sửa.
11. **Evidence**: `ap014/after-camera-picker-guest-all-scope.jpg` chỉ là màn camera, không thấy picker.
    `maestro/guest-saved-accounts-off.png` và `guest-saved-list.png` giống hệt nhau (cùng md5). Các file `maestro/*.png` là artifact
    `takeScreenshot` bị commit vào thư mục nguồn. Nên chuyển vào `plans/.../ap014/` hoặc bỏ.
    `maestro/guest-picker-saved.png` cho thấy chip Saved của khách có 1 row (bằng chứng một phần cho SAV-030, tới bước screenshot;
    chưa có bước pick + overlay).

## Đối chiếu từng trọng tâm

1. **Mất dữ liệu khi gộp**: PUT lỗi giữa chừng rồi chạy lại: OK, có test. Kill giữa chừng: OK (atomic write + PUT idempotent,
   lần launch sau `onStart` tự gộp lại). Đổi session: dừng trước PUT kế tiếp, có test (xem MINOR 1, 2). Điều kiện xoá:
   2xx đúng, 5xx/401/mạng đều giữ, có test. **Riêng 404 catch-all thì sai (M1).** Pose trùng: OK, nhờ server `ON CONFLICT`
   và store dedupe theo id.
2. **GuestSavedStore**: actor ghi tuần tự theo thứ tự gọi. `.atomic` nên không có file rách. File hỏng/rỗng đọc thành `[]`
   và lần lưu sau ghi đè (có test). Toàn app chỉ dùng 1 instance (`GuestSavedShared`). Lỗi ghi bị nuốt (MINOR 4).
3. **Tách session**: overlay và route `.guest` đều chỉ chạy khi không có session. Account save không ghi vào store khách
   (có mutation test). Sign-out không copy gì vào store. `resetForSessionChange` reload Saved/All. Còn thiếu test guard overlay
   (MINOR 5) và test tầng model (MINOR 7).
4. **Chờ ≤ readWait rồi reload**: không treo (store rỗng hoặc lỗi đầu tiên thì đi ngay, có test sau mutation). Có race reload (M2).
   Nháy UI chấp nhận được (MINOR 10).
5. **Camera picker Saved cho khách**: đọc qua route `.guest` đúng (unit + ảnh). Regression spinner khi session đổi (M3).
6. **Test có bắt lỗi không**: vòng mutation tốt và đã sửa test `testEmptyGuestCopyWaitsForNothing` không thể fail.
   Các lỗ còn lại: M1 (envelope catch-all), M2 (post khi đang loading), MINOR 5, 6, 7, 8.
7. **Hợp đồng server**: `PUT /api/me/saved/:poseId` → `200 {data: PublicPose}` (client decode `CommunityPoseDetailResponse`),
   `404 {error:{code:"NOT_FOUND"}}`, `401 UNAUTHORIZED` qua `accountAuthMiddleware` (client có refresh). `pose_id` là TEXT nên
   id lạ cũng ra NOT_FOUND, không ra 500. `git diff main..HEAD -- web/` rỗng. **Không cần đổi server; build 33 chạy được với prod.**

## Maestro

Các flow cần đăng nhập (TC-SAV-002/003/004/010/019/023/030) chạy trong gate, xem mục "Maestro trong gate" cuối file; chưa chạy trên build này.

**Unit test có đủ thay tạm SAV-019 không?** Đủ cho *luật gộp* (khi nào xoá, khi nào giữ, dừng khi đổi session, chỉ PUT, coalesce),
nên chấp nhận được cho review/merge trong lúc chờ. **Chưa đủ để release**, vì `GuestSavedMergeTests` dùng fake `put` và bỏ qua 3 khâu:
(a) trigger gộp trong wiring thật (`SessionScopeCoordinator` + `GuestSavedShared.merger`), không có test (MINOR 6);
(b) parse lỗi qua `APIClient` thật, đây đúng là chỗ M1 lọt; (c) màn Saved reload để hiện pose đã gộp (M2).
Đề xuất: thêm test (a) và test `URLProtocol` cho (b) trước khi merge. TC-SAV-019 Maestro phải PASS trước khi cắt `release/…`,
và flow nên sửa theo MINOR 9.

Known issue ngoài phạm vi (APSavedFilterRestore, back từ detail ra catalogue): AP-014 không đụng code đó. Có điều giờ khách cũng vào
được Saved nên nhiều người gặp lỗi này hơn. Không làm logic tệ hơn.

## Phản hồi review (Dev)

Test trước: `62908063` (test:), code sau: `db32d2d7` (fix:). **Chưa build, chưa chạy test** (chưa có slot): mới `swiftc -parse` các file đổi. RED/GREEN chạy khi có slot 1.

| Mục | Xử lý | Test |
|---|---|---|
| M1 | `GuestSavedMerger.isPoseGone`: chỉ drop khi code `NOT_FOUND` và message đúng `Pose not found`; "Route not found", 404 HTML, body lạ đều giữ pose | `GuestSavedMergeTests`: 3 ca qua `APIClient` thật + URLProtocol stub |
| M2 | Bỏ guard `.loading` ở observer `guestSavedMerged` (`load()` tự thay read cũ) | `testMergeThatLandsWhileTheListIsStillLoadingReadsAgain` |
| M3 | `CameraSavedScopeTaskKey`: key `saved-list-<isSignedIn>` | `testPickerSavedChipReloadsWhenTheSessionChangesWithTheSheetOpen` |
| 1 | `start()` nhớ generation; caller của session mới chờ run cũ xong rồi chạy lại | `testSecondSessionMergesWhatTheFirstOneLeftBehind` |
| 2 | `remove(id:savedAt:)`: chỉ xoá khi bản lưu vẫn là bản đã PUT | `testAPoseSavedAgainWhileItsPutWasOutStaysOnTheDevice` |
| 3 | Save/unsave khi đã đăng nhập gỡ bản khách của pose đó | `testSignedInSaveOrUnsaveRetiresTheGuestCopyOfThatPose` |
| 4 | `add` throw và rollback danh sách; `toggleSaved` báo lỗi như account save (unsave/`remove` vẫn nuốt lỗi ghi, ngoài phạm vi review) | `testAWriteThatFailsIsReportedAndLeavesTheListAsItWas`, `testGuestSaveThatCannotBeWrittenIsReportedByTheModel` |
| 5 | Chỉ thêm test | `testSignedInReaderDoesNotSeeTheGuestCopyAsSaved`, `testCommunityReadDoesNotWaitForTheMerge` |
| 6 | Chỉ thêm test | `SessionScopeCoordinatorTests.testSignInStartsTheGuestMergeAndSignOutDoesNot` (launch + sign-in gọi, sign-out không) |
| 7 | Thay test cũ bằng test tầng model + `SessionBoundary` thật | `testSignOutShowsTheGuestListNotTheAccountOne` |
| 8 | Assert `puts == ["a","b"]` thay cho đếm tập của fake | `testPoseAlreadyOnTheAccountIsNotDuplicated` |
| 9 | Flow 019 mở đầu: đăng nhập, bỏ lưu pose đầu catalogue trên tài khoản, đăng xuất, rồi mới lưu như khách | chạy trong gate |
| 10 | Không sửa (đúng design); TL báo PM | - |
| 11 | Gỡ 4 `maestro/*.png` khỏi git, `.gitignore` thêm `mobile/iosApp/maestro/*.png`; ảnh camera picker chụp lại khi có slot | - |

## Maestro trong gate

Chủ giữ nguyên mật khẩu QA nên không còn "CHỜ credential". Sau RED→GREEN, chạy mỗi flow một lần `run.sh` với `e2e.local.env` hiện có (nạp qua file, không argv, không in giá trị): TC-SAV-002, 003, 004, 010, 019, 023, 030. Phải PASS hết mới qua pre-merge. TC-SAV-019 (merge khi đăng nhập) là lõi của AP-014.

## Saved sau merge (019) — nguyên nhân và sửa

Flow 019 phát hiện: sau sign-in + merge, Saved chỉ hiện A,B, thiếu C; relaunch giữ session thì C có lại (server vẫn giữ C: bước trước sign-out cho thấy B,C). Nguyên nhân: `PoseCatalogCacheStore.poses(for:)` coi các hàng Saved do merge/lưu cục bộ ghi vào catalog là cả danh sách. Sửa: Saved chỉ được trả từ catalog khi một lần đọc remote đã ghi đè bucket Saved trong phiên hiện tại (`savedConfirmedEpoch`); chưa xác nhận thì chờ remote, remote lỗi thì trả phần có sẵn. Test: `PosesAdapterTests` (5 ca; RED `red-cache-saved.log`, GREEN `green-cache-saved.log`, TC-SAV-041). Ảnh: `019-c-missing-before-relaunch.jpg`, `019-c-after-relaunch.jpg`, `after-1-library-saved-merged.jpg`, `after-3-picker-saved.jpg` (ảnh detail "after" chưa chụp lại).

## Round 2 (Reviewer Opus, 6ebdb0c6..85d25875)

Phạm vi: vòng sửa `62908063` → `db32d2d7` (+ `97963cc7`, RED `a6e74441`), merge main `9bb75d01`, fix cache `31ed71ef` → RED `92c20b68`
→ `a9438fba`, Maestro `21df7a6a`/`e9ec37b5`, và merge main `85d25875` (chỉ có script, không đụng app). Chỉ đọc code, test và log.
Không build, không chạy sim.

### Verdict: CHANGES_REQUESTED (0 BLOCKER, 1 MAJOR, 6 MINOR)

M1–M3 và MINOR 1–9, 11 của vòng 1 đã sửa đúng, test bắt được lỗi (RED `red-fix-round.md`: 8 test fail đúng lý do). Fix cache sửa đúng
nguyên nhân SAV-019. Nhưng nó làm mọi lần mở app (cold start) đã đăng nhập phải chờ mạng mới hiện Saved. Đó là MAJOR R2-1.

### (a) Vòng 1 đã sửa đúng chưa

| Mục | Kết luận |
|---|---|
| M1 | OK. `GuestSavedStore.swift:143` khớp dương `NOT_FOUND` + `"Pose not found"`. 3 test qua `APIClient` thật + URLProtocol stub (Pose not found → drop; Route not found → giữ cả 2; HTML → giữ). Test "Route not found" fail ở RED. |
| M2 | OK. Bỏ guard `.loading` (`PosesFeature.swift:301`). `testMergeThatLandsWhileTheListIsStillLoadingReadsAgain` giữ read đầu, post notification, chờ read thứ 2, fail ở RED. |
| M3 | OK. `CameraSavedScopeTaskKey` (`CameraFeature.swift:2218`) cho `isSignedIn` vào key, view dùng đúng hàm này. Test hàm thuần, fail ở RED. |
| MINOR 1 | OK, nhưng gây ra lỗi mới R2-2 (đọc có thể chờ quá `readWait`). |
| MINOR 2 | OK. `remove(id:savedAt:)` (`:74`). `savedAt` so trong cùng một mảng nên ISO8601 làm tròn giây không ảnh hưởng. |
| MINOR 3 | OK. `:236`, có test. |
| MINOR 4 | OK cho `add` (rollback + throw, model báo `.failed`). `remove` vẫn nuốt lỗi ghi: chấp nhận được, hậu quả xấu nhất là pose hiện lại sau relaunch, không mất save. |
| MINOR 5 | OK. Cả 2 test đều fail nếu bỏ guard (đã soát bằng cách đọc code). |
| MINOR 6 | Phủ một phần, xem R2-6. |
| MINOR 7, 8, 9, 11 | OK. Flow 019 mới assert A, B, C mỗi pose đúng 1 lần ngay sau merge, không relaunch. |

### (b) Fix cache `savedConfirmedEpoch`

Đúng nguyên nhân: bucket Saved sau `clearSavedState` chỉ chứa các hàng do merge/save ghi vào, mà vẫn được đọc như cả danh sách.
Cờ xác nhận được set trong cùng transaction với kiểm tra epoch (`PoseServiceAdapter.swift:693`). `isSavedConfirmed` kiểm tra cả `sessionEpoch`
(`:531`), nên đổi phiên giữa chừng không thể để lại xác nhận cho phiên mới. Pose chưa có trong DB thì `forgetSavedConfirmation` (`:568`) huỷ xác nhận.
Lúc offline thật (airplane, lỗi nhanh), nhánh `catch` vẫn trả các hàng đang có, nên TC-OFF và hành vi offline của AP-013 không bị phá.

Còn 1 race (R2-3). Ngoài ra route `.all` có thể ghi xác nhận sai (R2-4).

### (c) 3 lệch Dev tự khai

1. **Xác nhận chỉ dựa trang 1**: chấp nhận. Cache chỉ mirror và chỉ trả cửa sổ đầu, các trang sau luôn đọc remote. Với cache thì "cả danh sách" chính là trang 1.
2. **Route `.all` chưa sửa**: chấp nhận. Sau mọi lần đăng nhập (không riêng merge), All đọc từ DB với cờ saved đã reset, rồi refresh nền sửa lại.
   Hậu quả chỉ là cờ saved/hàng saved-only hiện trễ, không mất dữ liệu. Đây là pattern có sẵn. Riêng chỗ All ghi xác nhận khi `fetchSaved` lỗi thì xem R2-4.
3. **Cold start online chờ remote cho Saved**: **MAJOR**, xem R2-1.

### MAJOR

**R2-1. Cold start đã đăng nhập: Saved và chip Saved ở picker chờ mạng, mạng chập chờn thì quay tối đa ~60 s (regression so với AP-013)**
- `PoseServiceAdapter.swift:415, 480`: `savedConfirmedEpoch` chỉ nằm trong RAM, mỗi lần launch là `nil`. Lần đọc Saved đầu tiên của mỗi lần mở app luôn
  phải chờ `GET /api/me/saved`, cộng thêm ≤3 s `settleBeforeRead` nếu còn bản khách. Trước fix: hiện ngay từ DB rồi refresh nền.
- Kịch bản: user đã đăng nhập, bucket Saved đã đầy đủ từ lần trước. Mở app ở chỗ sóng yếu (wifi có mà không ra mạng, tàu điện): Library › Saved hiện skeleton
  cho tới khi request timeout (APIClient dùng `URLSession.shared`, mặc định 60 s), rồi mới hiện các hàng có sẵn. Airplane mode thì lỗi nhanh nên TC-OFF vẫn PASS
  và không bắt được. Mạng tốt thì chỉ thêm một lượt GET.
- Fix nhỏ, giữ đúng sửa lỗi SAV-019: bucket chỉ thiếu khi **từ lần clear gần nhất chưa có lần đọc đủ nào**. Save/unsave/merge sau khi đã xác nhận thì bucket vẫn đủ.
  Vậy nên lưu cờ "đã xác nhận từ lần clear" xuống đĩa (bảng meta trong DB hoặc UserDefaults): `clearSavedState` xoá cờ, `persist` với `replacesSavedBucket` set cờ.
  Cold start dùng lại cờ đó nên vẫn cache-first. Phương án khác: chờ remote có giới hạn (~3 s) rồi trả hàng có sẵn và reload khi remote về.
- Test: (1) cache mới (giả lập relaunch) trên DB đã được xác nhận → đọc Saved không gọi remote (`savedCallCount == 0`), refresh nền vẫn chạy.
  (2) `clearSavedState` → relaunch → save local → đọc phải gọi remote (giữ `testSavingAfterSignIn…`). (3) TC-OFF thêm 1 ca remote treo (không lỗi nhanh)
  → hàng có sẵn hiện trong ≤ vài giây.
- Nếu PM chấp nhận cho build 33 thì phải mở ticket follow-up có hạn. Lỗi này nằm ở module offline AP-013 vừa ship.

### MINOR

**R2-2. `settleBeforeRead` không còn giới hạn bởi `readWait` khi run của phiên cũ còn bay** (`GuestSavedStore.swift:157, 171`).
`let task = await start()` nằm **trước** cuộc đua với timer. `start()` lại chờ run cũ xong (fix MINOR 1). Kịch bản: PUT của phiên X treo (mạng xấu),
user đổi sang Y (sign-out/sign-in, hoặc refresh lỗi rồi đăng nhập lại). Saved của Y quay tới khi PUT cũ timeout (~60 s), trái TC-SAV-028.
Fix: đưa `start()` vào trong Task của cuộc đua (`Task { let t = await self.start(); _ = await t.value; once.resume() }`).
Test: giữ PUT, bump generation, gọi `settleBeforeRead` với `readWait: 0.05` → phải về trong < 1 s.

**R2-3. GET bắt đầu trước một thay đổi bookmark vẫn ghi xác nhận** (`PoseServiceAdapter.swift:480-487, 693`). Merge có A, B, đọc đã quá 3 s nên GET đi.
Server xử lý GET trước PUT A, nhưng response GET về sau `handleBookmarkChange(A)`. Khi đó `persist` thay bucket bằng danh sách không có A và set xác nhận.
Reload của `guestSavedMerged` lại đọc bucket đã xác nhận nên vẫn thiếu A tới lần refresh sau. Cửa sổ hẹp (cần response bị đảo thứ tự), không mất dữ liệu.
Fix: đếm số lần `handleBookmarkChange`, chụp số đếm lúc bắt đầu load, chỉ set xác nhận khi số đếm không đổi. Test: dùng hook `setBeforeAccountScopedWriteForTesting`
chen `handleBookmarkChange(A, true)` giữa lúc fetch xong và lúc commit → đọc sau đó phải gọi remote.

**R2-4. Route `.all` ghi xác nhận cho bucket rỗng khi `fetchSaved` lỗi** (`PoseServiceAdapter.swift:1161`). `(try? fetchSaved) ?? .empty` nhưng vẫn
`replacesSavedBucket: true`. Từ `a9438fba`, lần ghi này còn **xác nhận** bucket rỗng. Sau đó user save 1 pose → Saved hiện đúng 1 pose, ẩn phần còn lại.
Đây đúng là lớp lỗi SAV-019, đi vào qua đường All. Việc xoá bucket khi lỗi là có sẵn; việc xác nhận là mới. Fix: `replacesSavedBucket` chỉ true khi `fetchSaved` thành công.
Test: All với saved 503 + community OK → save `d` → đọc Saved phải gọi remote.

**R2-5. Nhánh `forgetSavedConfirmation` không có test** (`:568`). Bỏ dòng này thì cả 5 test cache vẫn xanh. Đây chính là ca merge khi read đã xác nhận trước PUT
và pose khách không nằm trong catalogue cache. Test: xác nhận bucket `[b]` → `handleBookmarkChange("z", true)` với `z` không có trong DB → đọc Saved phải gọi remote.

**R2-6. Bằng chứng còn mỏng.**
- `SessionScopeCoordinatorTests.testSignInStartsTheGuestMergeAndSignOutDoesNot` (`SessionScopeCoordinatorTests.swift:220`): chặng sign-out không bắt chắc mutation.
  Nếu sign-out cũng gộp, lần gọi #2 sẽ fulfill `signInMerge` sớm. `waitUntilSettled` lại trả về **trước** khi Task merge của sign-in chạy, nên `count == 2` vẫn có thể đúng.
  Sửa: assert `calls.count == 1` ngay sau sign-out settle (hoặc dùng inverted expectation), rồi mới sign-in.
- `red-cache-saved.log` chỉ có 40 dòng cuối: "3 failures" nhưng chỉ thấy 1 test fail. Nên lưu danh sách test fail đầy đủ.
- Từ sau `a9438fba` (fix trong cache dùng chung của AP-013) chỉ mới chạy 138 test chọn lọc, chưa chạy full suite. Full 1396 là run trước fix.

### (d) Vùng AP-013 tự merge

Các merge `9bb75d01`/`052f6f84`/`6623654b`/`85d25875` không có hunk giải conflict trong app (`git show --cc` rỗng).
`SessionScopeCoordinator`: `handleSessionChange` giờ gồm `clearSavedState` + `CreatedPoseOffline.removeEverything()`. Merge khách vẫn chạy **sau** clear
(sau `noteFanOutSettled`), nên ghi cache của merge rơi vào epoch mới. `DatabaseRepositories`: bucket `.created` bị lọc khỏi `pose(id:)`/`count()`,
không đụng Saved. `PosesFeature`: `openOnline` offline vẫn trả true, nên pose khách đã lưu mở lúc offline không bị gắn "unavailable". Không thấy tương tác xấu.

### (e) Merge khách

Chỉ `PUT`. Không đường nào của merge gọi DELETE. Unsave/save khi đã đăng nhập chỉ gỡ **bản khách** (`:236`), không đụng save của tài khoản.
404 chỉ bị drop khi message đúng `"Pose not found"`. Mọi 404 khác, 5xx, 401, lỗi mạng đều giữ pose. Server không đổi (`git diff main..HEAD -- web/` rỗng).

### Maestro (theo log trong `maestro-logs/`)

- PASS: TC-SAV-001, TC-SAV-002, TC-SAV-019 (`ap014-maestro-SAV-019-…log`, A/B/C mỗi pose 1 lần, không relaunch), TC-OFF-001/002/003/004/010.
- FAILED rồi được thay bằng run PASS ở trên: `ap014-maestro-019-…log` (C chỉ hiện sau relaunch). Đây là lỗi mà `a9438fba` đã sửa.
- **CHƯA CHẠY** (run.sh từ chối vì disk < 3 GB): TC-SAV-003, TC-SAV-004, TC-SAV-010, TC-SAV-023, TC-SAV-030. Theo luật "Maestro trong gate" ở trên,
  các flow này phải PASS trước khi qua pre-merge. Sau khi sửa R2-1, chạy lại cả SAV-002 và SAV-019 vì cả hai đều đi qua đường đọc Saved của cache.

## Round 2 fix evidence (HEAD 80724792)

- Unit: 178 tests, 0 failures (`green-round2-test.log`): PosesAdapterTests, PosesPaginationTests, PoseSessionBookmarkTests, SessionScopeCoordinatorTests, GuestSavedMergeTests, GuestSavedStoreTests, PoseCatalogCreatedBucketTests, FeatureStateTests, PosesSessionBoundaryTests, PoseOfflinePrefetchTests.
- Mutation (`mutation-round2-test.log`, mutated source not committed, restored): removing `forgetSavedConfirmation()` turns `testSavingAPoseTheCatalogueDoesNotHoldForgetsTheConfirmation` red (PosesAdapterTests.swift:736, :737); removing the `bookmarkMark() != mark` condition turns `testAReadThatStartedBeforeABookmarkChangeDoesNotConfirmTheCatalogue` red at :688 (database keeps both `a` and `b`). No third test failed.
- Maestro on the fixed build, one run each, all exit 0 (`round2-maestro/`): TC-SAV-003, 004, 010, 019, 023, 030, TC-OFF-001, 002, 003, 004, 010. Screenshots: `round2-after-pose-detail.jpg`, `round2-019-final.jpg`.

## Round 3 (Reviewer Opus, 6fccd907..dfd26bfc)

Phạm vi: fix `cc339a34`, `08dec14c`, `ecf1fe21`, `80724792`; test `f45c07c0`, `7ff55cbd`, `2900dc24`; RED `028be722`; evidence `dfd26bfc`.
Chỉ đọc code, test và log. Không build, không chạy sim. Ảnh jpg không soát, chỉ dựa vào assert trong log Maestro.

### Verdict: APPROVED (0 BLOCKER, 0 MAJOR, 3 MINOR)

MAJOR R2-1 đã sửa đúng. R2-2..R2-5 sửa đúng và có test bắt được lỗi. Còn lại 2 race hẹp quanh đọc cũ (R3-1, R3-2), không mất dữ liệu,
tự lành ở lần refresh sau. Bằng chứng mutation còn thiếu một phần (R3-3). Không có mục nào chặn build 33.
Gate pre-merge vẫn phải có: full suite, và chạy lại TC-SAV-002.

### Đối chiếu R2

| Mục | Kết luận |
|---|---|
| R2-1 | OK. Cờ lưu trong `UserDefaults`, giá trị là `sub` của token (`PoseServiceAdapter.swift:281-297, 507-512`). `isSavedConfirmed` so cờ với `sub` hiện tại và với `sessionEpoch` (`:588-593`). Cold start đã đăng nhập đọc từ DB rồi refresh nền. Có test `testSavedRowsTheServerConfirmedAreStillTrustedAfterARelaunch`, fail ở RED (`savedCallCount` 2≠1). Cách lấy `sub` giống `AddPoseConsentStore.accountID`, chỗ đó đã có test. |
| R2-2 | OK. `start()` đã vào trong Task của cuộc đua (`GuestSavedStore.swift:157-170`). Test giữ PUT, đổi generation, đặt `readWait: 0.05`: ở RED test fail vì timeout 2 s. |
| R2-3 | OK, nhưng còn R3-1/R3-2. `persist` hạ `replacesSavedBucket` khi mark lệch (`:776-779`). Cờ chỉ được set khi mark không đổi (`:604-609`). Bản đọc cũ không được giữ trong memory (`:539, :558, :844`). |
| R2-4 | OK. `replacesSavedBucket: savedRead != nil` (`:1272`). Test All với saved timeout, fail ở RED. |
| R2-5 | OK. Có test, và mutation (bỏ `forgetSavedConfirmation()`) làm test đỏ ở `:736-737`. |
| R2-6 | (a) Chặng sign-out đã có `XCTAssertEqual(calls.count, 1)` sau 50 lần `Task.yield()`. Vẫn dựa vào thời gian nhưng đủ dùng. (b) `red-round2-failures.txt` liệt kê đủ 11 lỗi. (c) Full suite **vẫn chưa chạy**: `green-round2-test.log` chỉ có 178 test chọn lọc. Đúng luật TDD (full suite để tới lúc merge), nhưng là điều kiện của gate pre-merge. |

Quyết định TL đã chốt (cờ theo `sub`, thứ tự ghi/xoá, xoá tài khoản qua 401 → `clearSavedState`): không mở lại. Code khớp cả ba.
Thứ tự đúng ở `persist` (commit xong mới `confirmSavedAfterCommit`, `:783`) và ở `clearSavedState` (`resetSessionEpochAndConfirmation` chạy trước transaction xoá, `:801`).

### (1) `UserDefaultsSavedConfirmation` và `@unchecked Sendable`

An toàn. Đây là `struct` chỉ có 2 `let` (`defaults`, `key`), không có state nào thay đổi được. `UserDefaults` thread-safe theo tài liệu.
`@unchecked` chỉ cần vì SDK không đánh dấu `UserDefaults` là `Sendable`. `InMemorySavedConfirmation` có `var scope`, nhưng được `NSLock` bảo vệ.
Hai hàm của cờ đều được gọi bên trong `lock` của cache store, cùng với `accountScope()`. `accountScope()` đọc Keychain qua `KeychainTokenStorage`.
Storage này có lock riêng, cache trong RAM sau lần đọc đầu tiên, và không bao giờ gọi ngược lại cache store, nên không có deadlock.
Chi phí là 1 lần `SecItemCopyMatching` mỗi lần launch, chạy trong lúc giữ lock. Chấp nhận được.

### (2) Còn đường nào thay bucket bằng dữ liệu cũ

Thay **bucket** thì không còn đường nào:
- Đọc `.saved` lúc chưa xác nhận: hạ cờ replace khi mark lệch.
- Đọc từ mạng khi DB trống: hạ cờ replace khi mark lệch.
- Refresh nền `scheduleRefresh`: dùng mark chụp lúc `poses(for:)` bắt đầu, nên mọi thay đổi bookmark từ trước khi lên lịch đều được tính.
- Route `.all` trang 1: cùng đi qua `persist`. Saved lỗi thì không replace.
- Các trang sau là `networkOnly`. `writeCreated` không đụng hàng saved. Community replace chỉ hạ hàng saved xuống bucket saved, không xoá.
- Merge khách đi qua `PoseCachingBookmarkService`, nên cũng tăng mark.

Nhưng "chỉ upsert" vẫn ghi dữ liệu cũ theo chiều ngược lại (R3-1). Ngoài ra, chỗ kiểm tra mark để giữ memory không nguyên tử (R3-2).

### (3) Mutation log có đủ không

Chỉ đủ một phần.
- `mutation-round2-test.log` là **một** lần chạy với 2 mutation cùng lúc. Log không ghi diff của source đã sửa.
  Mỗi test đỏ trỏ đúng một đường, nên vẫn quy được lỗi về từng mutation. Mutation này chứng minh được R2-3 (điều kiện trong `persist`) và R2-5.
- RED chứng minh R2-1, R2-2, R2-4, và chứng minh 2 test thứ tự ghi/xoá có kiểm tra. Nhưng 2 test thứ tự đỏ ở RED vì chưa nối cờ
  (`events == []`), chứ không phải vì sai thứ tự. Đọc code thì test vẫn bắt được đảo thứ tự: probe đọc qua một connection khác của pool WAL,
  nên nếu cờ được set trong transaction thì probe chỉ thấy 0 hàng. Có điều chưa có run nào chứng minh việc này.
- Chưa mutate: guard memory `bookmarkMark() == mark` (`ecf1fe21`; đọc code thì `testAReadThatStarted…` sẽ đỏ), guard mark trong
  `confirmSavedAfterCommit`, guard mark trong `scheduleRefresh` (không có test nào chạy refresh nền khi có bookmark đổi giữa chừng),
  và chỗ so `sub` (`testAnotherAccount…` phủ được).
- Xem R3-3.

### MINOR

**R3-1. Đọc cũ đi cùng một lần unsave làm pose sống lại trong catalogue** (`PoseServiceAdapter.swift:776-780, 352-356`).
Khi mark lệch, `persist` chỉ bỏ phần replace. Các write nguồn `.saved` vẫn được upsert với `status = saved`.
- Kịch bản: Saved đã được xác nhận và đang mở, refresh nền (`scheduleRefresh`) đã gửi đi. User bỏ lưu X.
  Server xử lý GET trước DELETE, nên danh sách trả về vẫn có X.
- `handleBookmarkChange(X, false)` xoá hoặc hạ hàng X. Sau đó refresh về, mark lệch → upsert X lại là saved.
- Cờ xác nhận vẫn còn, vì không ai xoá nó. Vậy lần đọc Saved kế tiếp trả từ DB và **X hiện lại**. Lần refresh sau mới sửa.
- Không mất dữ liệu, server đúng. Trước `80724792` cũng bị như vậy (khi đó là full replace), nên đây không phải regression.
  Nhưng chiều save đã sửa còn chiều unsave thì chưa.
- Fix: khi mark lệch, bỏ các write `.saved` của những pose đã đổi bookmark kể từ mark. Cách gọn hơn: bỏ toàn bộ write `.saved` của lần đọc đó,
  vì không có cờ nào được set và lần đọc sau sẽ hỏi lại.
- Test: xác nhận `[a, x]` → `scheduleRefresh` với remote giữ `[a, x]` → `handleBookmarkChange("x", false)` → chạy refresh → đọc Saved
  phải ra `[a]`.

**R3-2. Kiểm tra mark rồi mới ghi memory, 2 bước không nguyên tử. `handleBookmarkChange` cũng xoá memory trước rồi mới tăng mark**
(`:539, :558, :844` so với `:643-644`).
- Đọc: `bookmarkMark() == mark` (lấy lock) → `store(memoryEntry:)` (lấy lock lần nữa).
- Bookmark: `invalidateSavedSensitiveEntries()` → `noteBookmarkChange()`.
- Chuỗi xen kẽ: đọc vượt kiểm tra → bookmark xoá memory → đọc ghi entry cũ → bookmark tăng mark. Kết quả là entry cũ coi như "fresh" trong 300 s.
  Lần reload ngay sau toggle (`PosesViewModel`) trả đúng entry này, thiếu pose vừa lưu.
- Cửa sổ chỉ cỡ micro-giây, giữa 2 lần lấy lock trên 2 thread, nên mức độ thấp.
- Fix: tăng mark và xoá memory trong **cùng một** lần lấy lock. Bên đọc thì gộp thành `storeIfUnchanged(entry, key, mark)`, kiểm tra và ghi trong 1 lần lấy lock.
  Không cần test race, chỉ cần soát code.

**R3-3. Bằng chứng chưa trọn.**
- Mutation: chạy riêng từng mutation và lưu diff của source đã sửa vào log.
  Thêm mutation cho guard memory (`ecf1fe21`), guard mark của `confirmSavedAfterCommit`, và đảo thứ tự ghi/xoá cờ.
- TC-SAV-002 chưa chạy lại sau fix R2-1, dù vòng 2 đã yêu cầu. SAV-019 đã chạy lại và PASS.
- Full suite chưa chạy sau 2 vòng fix trong cache dùng chung của AP-013.
- Không có flow hay test nào cho ca "cold start, remote treo", tức test (3) của R2-1. Unit test relaunch đã phủ đường cache-first, nên mục này để tham khảo.

### Ghi chú (không tính)

- `confirmSavedAfterCommit` đọc `sub` **lúc commit**, không phải lúc bắt đầu đọc. Có thể xảy ra chuỗi sau: đổi thẳng A → B mà không sign-out,
  token B đã lưu nhưng fan-out `clearSavedState` chưa chạy, và đúng lúc đó một lần đọc của A commit.
  Khi đó cờ = B nằm trên các hàng của A, rồi bị `clearSavedState` xoá ngay sau.
  Chỉ còn lại nếu app crash đúng trong cửa sổ mili-giây đó. Muốn chặt hơn thì chụp `sub` cùng lúc với epoch và chỉ confirm khi `sub` không đổi.
- Thứ tự "crash-safe" đúng với crash của app. Với mất nguồn, SQLite (WAL) và cfprefsd không đảm bảo thứ tự lẫn nhau. Có thể bỏ qua.

### Maestro (`round2-maestro/summary.txt`)

PASS (exit 0, không có bước FAILED, chỉ SKIPPED nhánh điều kiện): TC-SAV-003, 004, 010, 019, 023, 030, TC-OFF-001, 002, 003, 004, 010.
SAV-019 assert A, B, C đều hiện sau merge. Không thấy giá trị env nào trong log, chỉ có tên biến.
Thiếu: TC-SAV-002 chạy lại (R3-3).

### Round 3 decisions (Dev)

- R3-1: fixed. `persist` drops the Saved confirmation when a Saved-replacing read lands after a bookmark change, so the next Saved read asks the server. Test: `testAnUnsaveDuringARevalidationIsNotUndoneByItsOlderList`.
- R3-2: accepted. The window is two lock acquisitions on two threads (microseconds); the worst outcome is one stale in-memory entry that the next read replaces, with the database and the server correct. Merging the checks into one lock would touch every memory read for no observable change.
- R3-3: one more mutation in the slot run: swap the order of "drop the flag" and "remove the rows" in `clearSavedState`; `testTheConfirmationIsClearedBeforeTheSavedRowsAreRemoved` must go red.

### Round 3 pre-merge evidence (HEAD 74c52050)

- RED `red-round3-test.log` (fix reverted for the run): `testAnUnsaveDuringAnAllReadIsNotUndoneByItsOlderList` red at :677/:678. The refresh-based test was replaced: a stale background refresh is dropped by the generation guard before `persist`, so only a direct whole-catalogue read reaches the code the fix changes.
- GREEN affected 179/0 (`green-round3-test.log`); mutation R3-3 red on `testTheConfirmationIsClearedBeforeTheSavedRowsAreRemoved` only (`mutation-round3-test.log`, `mutation-round3.diff`).
- Full unit 1412/0 (`fullsuite-round3-test.log`); `scripts/tests` OK.
- Maestro `affected-tests.sh main --pre-merge` flows plus every TC-SAV-* / TC-OFF-* (66 flows, `round3-maestro/`): 64 passed first run. TC-SAV-012 asserted the sign-in wall that the guest Saved list replaced; the flow now expects the empty guest list (passes). TC-SAV-023 failed once on a server "request timed out" at sign-in and passed on rerun with no change.
