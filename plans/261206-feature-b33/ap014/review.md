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

## Maestro chờ

Đang chờ credential rotation / PM pause, chưa chạy trên build này:

- TC-SAV-002
- TC-SAV-003
- TC-SAV-004
- TC-SAV-010
- TC-SAV-019
- TC-SAV-023
- TC-SAV-030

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
| 9 | Flow 019 mở đầu: đăng nhập, bỏ lưu pose đầu catalogue trên tài khoản, đăng xuất, rồi mới lưu như khách | chờ credential rotation |
| 10 | Không sửa (đúng design); TL báo PM | - |
| 11 | Gỡ 4 `maestro/*.png` khỏi git, `.gitignore` thêm `mobile/iosApp/maestro/*.png`; ảnh camera picker chụp lại khi có slot | - |

## Maestro chờ (CHỜ — credential rotation)

TC-SAV-002, TC-SAV-003, TC-SAV-004, TC-SAV-010, TC-SAV-019, TC-SAV-023, TC-SAV-030.

TC-SAV-019 (merge khi đăng nhập) **phải PASS trước khi cắt `release/…`**; unit test của merger chỉ đủ cho review/merge.

## Ảnh before / after

Before: khách trên main `d605a5a5` (TL chụp). After: nhánh này, ảnh từ vòng GREEN trước fix round (fix round chưa có slot nên chưa chụp lại).

| Màn | Before | After |
|---|---|---|
| Library › Saved | `before-1-library-saved.jpg` | `after-guest-saved-with-pose-accounts-off.jpg` (có pose đã lưu), `after-guest-saved-empty.jpg` (chưa lưu gì) |
| Chi tiết pose sau khi bấm Save | `before-2-pose-detail-after-save.jpg` | chưa có ảnh after cùng màn (flow 017/018 kiểm "Remove from saved" bằng assert, không chụp) |
| Chip Saved trong camera picker | `before-3-picker-saved.jpg` | `after-camera-picker-guest-all-scope.jpg` chỉ là màn camera, không thấy picker (review MINOR 11): chụp lại khi có slot |

Còn thiếu: after của chi tiết pose, after của picker, ảnh sau khi đăng nhập và gộp (SAV-019, CHỜ credential rotation).
