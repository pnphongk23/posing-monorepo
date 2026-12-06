# Build 33 — AP-015 banner offline · AP-013 offline pose · AP-014 Save

TL: b797e071 · PM: 46f7d079 · worktree `~/Git/ai-pose-feat33` (workspace wks_f51a6b1924075083), base main local 3b5cd44e.
Thứ tự: AP-015 → AP-013 → AP-014 → TestFlight 1.1.1 (33). Mỗi goal 1 nhánh từ main local mới nhất, merge --no-ff sau review APPROVED.
TDD (ops/decisions.md 2026-12-04): TC trong docs/qa/test-cases/*.md + unit case → commit `test:` + log RED đúng lý do → TL duyệt → code → green theo diff → --pre-merge trước merge.
Không đổi server/API, không cờ remote prod. Build 33 chạy với server prod hiện tại.

## AP-015 [S] Banner offline ở Create lúc mở app dù online
Nhánh `fix/ap015-offline-banner`.
Đọc code (TL, chưa chứng minh):
- Banner = `jobsService.isOffline` (CreateHomeScreen.swift:108). `JobsService.isOffline` mặc định `false`; chỉ thành `true` ở `catch is URLError` trong `refresh()` (JobsService.swift:~341) — mọi URLError, không phân biệt.
- Lúc mở app có nhiều refresh chồng nhau: `.task` (CreateHomeScreen:127), `startPolling()` (:131), scenePhase `.active` (:134), `.signedIn` (JobsService:277). `.task` bị SwiftUI huỷ khi view đổi identity → URLSession ném `URLError(.cancelled)` → `isOffline = true` → banner ở lại tới lần poll thành công kế (≥5 s) hoặc lâu hơn.
- Giả thuyết PM "monitor mặc định offline" không khớp JobsService (không dùng NWPathMonitor); Dev phải loại trừ bằng bằng chứng.
Giả thuyết cần chứng minh/loại trừ: H1 `.cancelled` bị coi là offline; H2 lỗi tạm lúc khởi động (timeout/-1005) bị coi là offline không qua xác nhận; H3 nguồn offline khác (monitor default).
Test case:
- TC-EXT-0xx (extract-jobs.md): mở app online → Create không hiện `create.offlineBanner` trong 10 s đầu (Maestro, tự ghim cờ extract + tài khoản signed-in nếu cần cho Create list).
- Unit JobsServiceTests: refresh bị huỷ (URLError.cancelled / Task cancelled) → `isOffline == false`, rows giữ nguyên.
- Unit: refresh lỗi `.notConnectedToInternet` → `isOffline == true` (giữ hành vi offline thật).
- Unit: offline rồi refresh thành công → `isOffline == false` (hồi quy).
- Theo nguyên nhân thật Dev tìm ra: thêm case tái hiện đúng nguyên nhân đó (vd hai refresh chồng nhau, cái sau huỷ cái trước).
Nghiệm thu: red đúng lý do → green; ảnh sim trước/sau `plans/261206-feature-b33/ap015/`; review Opus APPROVED.

## AP-013 [M] Offline: pose của mình + community đã tải
(chi tiết TC viết sau khi scout xong — TL bổ sung trước khi giao Dev)
Phạm vi: list, detail (ảnh + skeleton), dùng trong camera khi offline. Community chưa mở → trạng thái rõ ràng. Cache có trần dung lượng; list dùng bản downsample (skeleton gốc ~4,8 MB); xoá theo SessionScope khi sign-out/đổi tài khoản.

## AP-014 [M] Save → Library › Saved
(chi tiết TC viết sau khi scout xong)
Phương án (a): khách lưu local; đăng nhập thì gộp lên tài khoản, không mất; Save miễn phí. Server/API hiện tại phải đủ — nếu không, báo PM trước.

### AP-013 — TL chốt sau chẩn đoán (2026-12-06, ap013/diagnosis.md)
- Hỏng: (1) Created khi mở lại app offline trống (JobsService chỉ giữ trong RAM); (2) pose private chỉ có trên mạng (JobPoseDetailLoader) → detail + camera private không vào được; (3) pose community chưa mở không có trạng thái offline; key Kingfisher khác nhau theo size → mở rồi vẫn có thể hụt ở camera.
- Thiết kế duyệt = diagnosis §6, mục 1–6 và 8. Mục 7 (Created trong camera picker): NGOÀI PHẠM VI. Pose private vào camera bằng "Try this pose" từ detail là đủ.
- Pose tự tạo: bản downsample lưu ở Application Support theo tài khoản, không backup, trần 50 MB hoặc 30 pose, xoá cái xem lâu nhất trước. Không lưu skeleton gốc full-size. Community giữ Kingfisher (Caches, 200 MB/30 ngày).
- Copy offline tiếng Anh theo diagnosis §6.6.
- Maestro offline: launch arg debug (theo tiền lệ -AIPoseSavedOfflineFixture), chỉ có trong DEBUG, Release không có.
- TC: TC-OFF-001..009 + unit trong diagnosis §7.
- Ảnh: commit tối đa ~6 ảnh chính đã nén vào plans/.../ap013/; bộ đầy đủ để ở ~/ai-pose-evidence/ap013/.
- Thứ tự: AP-013 rebase lên main sau khi AP-015 merge (cả hai cùng sửa JobsService). Hai Dev dùng chung một slot build, lần lượt.
- Copy (PM 2026-12-06, thay §6.6): pose có cache luôn hiện. Có rows khi offline → "You're offline. Showing poses saved on this device."; Created trống khi offline → "You're offline. Poses you create will be kept here once they load online."; pose chưa tải (detail/camera/private) → "Available when you're back online."
