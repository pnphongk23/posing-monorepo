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
4. **UI gate**: `showsSaveControl` chỉ phụ thuộc `isPrivate`. `LibrarySegment.visible` luôn có Saved. `SavedPosesScreen` bỏ gate cờ; khách vào `.list` (không còn `saved.signIn`). Camera picker chip Saved của khách **giữ nguyên** (ngoài phạm vi — hỏi TL).
5. **Gộp khi đăng nhập** — `GuestSavedMerger` (actor, một lần chạy tại một thời điểm, các caller chờ cùng task):
   - Với từng mục theo savedAt: `PUT /api/me/saved/:id`. **chỉ 2xx mới xoá** mục đó khỏi store (PM chốt); lỗi mạng/5xx/401/hủy → dừng, các mục còn lại giữ nguyên, thử lại lần sau; 404 (pose hết published) → giữ lại ở local, không chặn các pose sau (không xoá khi chưa có xác nhận 2xx; hệ quả: pose đó nằm lại trong Saved của khách, hiện ngoài phạm vi).
   - Trước mỗi PUT kiểm `boundary.currentGeneration` == lúc bắt đầu; đổi (đăng xuất / 401 / đổi tài khoản) → dừng, không PUT bằng token tài khoản khác.
   - Chạy lại an toàn (PUT idempotent, mục đã gộp đã bị xoá). Không bao giờ ghi đè danh sách server, chỉ thêm.
   - Mồi gộp ở 3 chỗ, cùng một merger: (a) **đường đọc Saved/All có session** gọi `await merger.run()` trước khi fetch (không đua giữa gộp và nạp danh sách — không cần thứ tự sự kiện), (b) `SessionScopeCoordinator` khi `.signedIn` và lúc khởi động đã có session (thử lại sau lỗi mạng), (c) không polling.
   - Lỗi gộp không chặn đọc Saved; phần chưa gộp nằm lại ở store và sẽ gộp ở lần đọc/khởi động kế tiếp (chấp nhận: ngay lúc đó chưa thấy trong list tài khoản).
6. **Đua đăng nhập/đăng xuất**: sign-out không động tới store (tài khoản không bao giờ copy vào store của khách); Saved của tài khoản cũ do `resetForSessionChange` + `cache.clearSavedState()` xoá như cũ. Khách lưu mới sau đăng xuất vào store → gộp vào tài khoản **kế tiếp** đăng nhập (TC-SAV-024). Lưu/bỏ lưu đang bay lúc đổi phiên: `toggleSaved` đã dùng ticket nên bị `.discarded`.

## File sẽ sửa
Mới: `Features/Poses/GuestSavedStore.swift` (store + merger + `PoseSessionBookmarkService`).
Sửa tối thiểu: `PosesFeature.swift` (protocol default, `toggleBookmark`, `SavedPosesScreen` gate, `SavedSurfaceStage` giữ), `APPoseDetail.swift` (`showsSaveControl`, gate intent), `PoseServiceAdapter.swift` (route guest, overlay, merge trước read; bootstrap dựng service mới), `LibraryScreen.swift` (Saved luôn hiện), `SessionScopeCoordinator.swift` (mồi merge), `ContentView`/bootstrap wiring. Không đụng `DatabaseRepositories.swift`.
Test: `GuestSavedStoreTests`, `GuestSavedMergeTests`, `PoseSessionBookmarkTests`; sửa `APShellTests`, `LibrarySegmentTests`, `APSavedListTests` (gate cờ). Maestro: viết lại SAV-001, thêm 017/018/019/023.

## TC (docs/qa/test-cases/saved-bookmarks.md, TC-SAV-017…027; 001/007 cập nhật)
017 khách lưu/bỏ lưu · 018 cờ account tắt vẫn lưu · 019 gộp thành công (local rỗng, tài khoản đủ) + pose trùng không nhân đôi · 020 lỗi mạng giữa chừng rồi chạy lại · 021 404 giữ pose ở local, không chặn pose khác · 022 phiên đổi giữa chừng · 023 đăng xuất → Saved trống như khách mới · 024 tài khoản khác nhận bộ của máy · 025 persist qua relaunch/file hỏng · 026 không paywall · 027 khách thấy trạng thái đã lưu ở catalogue.

## Câu hỏi cho TL
1. Camera picker chip Saved của khách: giữ gate đăng nhập (đề xuất, ngoài build 33) hay hiện danh sách khách?
2. Saved của khách có cần dòng gợi ý "Đăng nhập để đồng bộ" không (đề xuất: không, YAGNI)?
