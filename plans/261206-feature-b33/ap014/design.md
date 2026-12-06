# AP-014 Save → Library › Saved (design, chờ TL duyệt)

## Luồng hiện tại (đã đọc code)
- Server `savedRoutes.ts`: GET/PUT/DELETE `/api/me/saved`, cần token. PUT idempotent (ON CONFLICT DO NOTHING), 404 nếu pose không published/thiếu media. Đủ cho merge, **không cần đổi API**.
- Detail `toggleBookmark()` (PosesFeature:1808): `return` nếu `account_enabled` tắt; không session → `.signIn` (mở sign-in), không lưu gì. Nút Save ẩn khi cờ tắt (`PoseDetailSaveVisibility`).
- `PosesViewModel.toggleSaved` chỉ lưu sau khi server xác nhận (`savedOverrides`); reset theo `SessionScope` khi đổi phiên.
- Saved: `SavedPosesScreen` trả `EmptyView` khi cờ tắt; khách thấy `saved.signIn`. `LibrarySegment.visible` ẩn Saved khi cờ tắt. Adapter: khách đọc `.saved` → rơi về community.
- Không có chỗ lưu pose của khách. Save hiện không đi qua Premium gate nào (TC-SAV-026 chỉ khoá hồi quy).

## Thiết kế (cách gộp: PM đã chốt — gộp lên tài khoản rồi xoá local từng pose sau 2xx, không mất pose nào)
1. **Lưu local của khách**: `GuestSavedStore` (actor, file JSON `Application Support/guest-saved.json`, ghi atomic). Mỗi mục = snapshot NativePose (id, name, category, imageURL, guideURL, instructions) + savedAt. Hiển thị không cần mạng. File hỏng/không đọc được → danh sách rỗng. Không đổi schema SQLite (tránh va AP-013).
2. **Định tuyến lưu**: `PoseSessionBookmarkService: PoseBookmarkServing` quyết định mỗi lần gọi: có session → `PoseCachingBookmarkService(API)` như cũ; không → `GuestSavedStore`. Thêm `savePose(pose:)` vào protocol với default gọi `savePose(poseId:)` (test double cũ không phải sửa); guest override để lấy snapshot. `bookmarkService` luôn non-nil → bỏ `guard isAccountFeatureEnabled` và nhánh `.signIn` khi Save.
3. **Đọc Saved cho khách**: `PoseAPIServiceAdapter.route(for: .saved)` không session → route mới `.guest` đọc store (phân trang local, lọc `query` local như saved). Community/All không session: overlay `isSaved=true` theo id trong store (TC-SAV-027).
4. **UI gate**: `showsSaveControl` chỉ phụ thuộc `isPrivate`. `LibrarySegment.visible` luôn có Saved. `SavedPosesScreen` bỏ gate cờ; khách vào `.list` (không còn `saved.signIn`).
5. **Gộp khi đăng nhập** — `GuestSavedMerger` (actor, một lần chạy tại một thời điểm, các caller chờ cùng task):
   - Với từng mục theo savedAt: `PUT /api/me/saved/:id`. **Chỉ 2xx mới xoá** mục khỏi store (PM chốt). Một ngoại lệ (TL duyệt): 404 mà body lỗi đúng là `NOT_FOUND` của route saved (`PoseAPIError.code == "NOT_FOUND"`) → pose đã hết published, xoá. 404 lạ (code `"404"` không có envelope, HTML proxy, route không tồn tại) = lỗi tạm, giữ.
   - Lỗi mạng/5xx/401/hủy → dừng, các mục còn lại giữ nguyên, thử lại lần sau.
   - **Invariant: merge chỉ THÊM (PUT), không bao giờ DELETE trên server.** Pose khách đã bỏ lưu trước khi đăng nhập không còn trong store nên không bị đụng.
   - Chạy lại an toàn (PUT idempotent, mục đã gộp đã bị xoá). Không bao giờ ghi đè danh sách server, chỉ thêm.
   - Mồi gộp: (a) **đường đọc Saved/All có session** gọi `merger.settleBeforeRead()` trước khi fetch; (b) `SessionScopeCoordinator` khi `.signedIn` và lúc khởi động đã có session (thử lại sau lỗi mạng). Cùng một merger, chạy coalesced; không polling.
   - **Đọc không treo vì merge**: `settleBeforeRead()` chờ tối đa `GuestSavedMerger.readWait` (= 3 s, hằng số). Store khách rỗng → không chờ, không PUT. PUT đầu lỗi mạng → merge dừng ngay nên đọc đi tiếp ngay. Quá 3 s → đọc list tài khoản luôn, merge chạy tiếp nền. Merge xong có pose được gộp → merger phát `Notification.guestSavedMerged`; `PosesViewModel` (filter Saved/All, có session) `load()` lại. Lỗi gộp không chặn đọc.
6. **Đua đăng nhập/đăng xuất**: sign-out không động tới store (tài khoản không bao giờ copy vào store của khách); Saved của tài khoản cũ do `resetForSessionChange` + `cache.clearSavedState()` xoá như cũ. Khách lưu mới sau đăng xuất vào store → gộp vào tài khoản **kế tiếp** đăng nhập (TC-SAV-024). Lưu/bỏ lưu đang bay lúc đổi phiên: `toggleSaved` đã dùng ticket nên bị `.discarded`.

## File sẽ sửa
Mới: `Features/Poses/GuestSavedStore.swift` (store + merger + `PoseSessionBookmarkService`).
Sửa tối thiểu: `PosesFeature.swift` (protocol default, `toggleBookmark`, `SavedPosesScreen` gate, `SavedSurfaceStage.resolve`: khi phiên đã xác định luôn `.list`, camera picker dùng chung nên khách thấy list khách ở chip Saved), `APPoseDetail.swift` (`showsSaveControl`, gate intent), `PoseServiceAdapter.swift` (route guest, overlay, merge trước read; bootstrap dựng service mới), `LibraryScreen.swift` (Saved luôn hiện), `SessionScopeCoordinator.swift` (mồi merge), `CameraFeature.swift` (`CatalogueSavedPosesService` + presentation: bỏ nhánh sign-in), `ContentView`/bootstrap wiring. Không đụng `DatabaseRepositories.swift`.
Test: `GuestSavedStoreTests`, `GuestSavedMergeTests`, `PoseSessionBookmarkTests`; sửa `APShellTests`, `LibrarySegmentTests`, `APSavedListTests` (gate cờ). Maestro: viết lại SAV-001, thêm 017/018/019/023/030 (030: khách lưu → camera picker › Saved thấy pose, chọn được, overlay hiện); cập nhật TC-CAM-033 (hiện gate khách) theo hành vi mới.

## TC (docs/qa/test-cases/saved-bookmarks.md, TC-SAV-017…027; 001/007 cập nhật)
017 khách lưu/bỏ lưu · 018 cờ account tắt vẫn lưu · 019 gộp thành công (local rỗng, tài khoản đủ) + pose trùng không nhân đôi · 020 lỗi mạng giữa chừng rồi chạy lại · 021 404 giữ pose ở local, không chặn pose khác · 022 phiên đổi giữa chừng · 023 đăng xuất → Saved trống như khách mới · 024 tài khoản khác nhận bộ của máy · 025 persist qua relaunch/file hỏng · 026 không paywall · 027 khách thấy trạng thái đã lưu ở catalogue.

## Quyết định của TL (đã duyệt)
Camera picker khách: PM chốt BẮT BUỘC hiện list khách qua cùng route `.guest`, không giữ gate dù phải sửa file camera. Không thêm dòng "Đăng nhập để đồng bộ". 404 NOT_FOUND xoá, 404 lạ giữ. Merge không bao giờ DELETE server.
