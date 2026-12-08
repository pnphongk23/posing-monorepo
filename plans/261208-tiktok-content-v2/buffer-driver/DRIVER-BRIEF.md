# AP-005 v2 · Buffer driver brief (Claude in Chrome): 5 bài Notify Me, lên lịch 2 bài/ngày

Chủ duyệt 6 bài tuần 1 (2026-12-08). Đưa **5 bài** lên Buffer ở chế độ **Notify Me**: KHÔNG tự đăng. Tới giờ Buffer gửi thông báo, chủ tự chọn nhạc rồi bấm đăng trong app TikTok.
**v03 KHÔNG đưa lên.** Không Postiz.
Làm trên phiên Buffer chủ ĐÃ đăng nhập trong Chrome thật (https://publish.buffer.com), channel TikTok **posing.camera.app**.

Thư mục làm việc: `/Users/phamnhuphong/Git/ai-pose/plans/261208-tiktok-content-v2/buffer-driver/`. Ghi log từng bước, có giờ, vào `progress.md`.
Có nghi ngờ thì DỪNG và báo. Không đoán mà bấm.

| Bài | Ảnh (đúng thứ tự tên file) | Caption (dán nguyên văn cả file) | Lịch (giờ Buffer = Bangkok = giờ VN) |
|---|---|---|---|
| v01 | `/Users/phamnhuphong/Git/ai-pose/marketing/tiktok/v2/v01/out/01.png` … `06.png` | `.../v2/v01/caption.txt` | 08/12/2026 20:30 |
| v02 | `.../v2/v02/out/01…06.png` | `.../v2/v02/caption.txt` | 09/12/2026 11:30 |
| v04 | `.../v2/v04/out/01…06.png` | `.../v2/v04/caption.txt` | 09/12/2026 20:30 |
| v05 | `.../v2/v05/out/01…06.png` | `.../v2/v05/caption.txt` | 10/12/2026 11:30 |
| v06 | `.../v2/v06/out/01…06.png` | `.../v2/v06/caption.txt` | 10/12/2026 20:30 |

## An toàn (nguyên văn)
operate only in a tab it opens; do not read/touch other tabs; no sharing/publishing-to-public/payment/settings changes; no uploading anything except the agreed inputs; if login or a plan limit blocks, stop and report.

Thêm:
- KHÔNG chọn Automatic. KHÔNG "Publish Now" hay "Share Now".
- KHÔNG đổi cài đặt Buffer, channel, múi giờ, Posting schedule. KHÔNG nâng gói hay nhập thanh toán.
- KHÔNG xoá hay sửa bài khác trong queue/Sent. KHÔNG đụng channel khác.
- KHÔNG đăng nhập lại, KHÔNG 2FA, KHÔNG in secret. Gặp login → DỪNG (BLOCKED).
- KHÔNG đổi Chrome hay extension settings. KHÔNG kill process.

## Các bước (mỗi bài)
1. Load tool Claude in Chrome (ToolSearch "claude-in-chrome"). Mở TAB MỚI vào https://publish.buffer.com.
   - Xác nhận đã đăng nhập, có channel TikTok posing.camera.app.
   - Ghi múi giờ đang hiển thị. Không phải Bangkok/GMT+7 thì DỪNG, báo.
2. New Post → chỉ chọn channel TikTok posing.camera.app.
3. Upload 6 ảnh theo thứ tự 01→06.
   - Dùng input file ẩn + `file_upload` + dispatch drop, như lần trước (skill `claude-chrome-driver`).
   - Mỗi bài khoảng 13–18 MB, nên chia **3 + 3** (≤10 MB/lần).
   - Kiểm thứ tự thumbnail.
4. Dán caption nguyên văn. Title: dòng đầu caption, cắt ≤90 ký tự.
5. Chọn **Notify Me**. AI-Generated: để TẮT (5 bài này là ảnh thật).
6. Set Date and Time đúng lịch trong bảng → **Schedule Post**.
   - Buffer Free giới hạn số bài chờ mà báo hết chỗ thì DỪNG.
7. CHECK: mở Queue, thấy bài đúng ngày giờ, có nhãn Notify Me / "Reminder", đủ 6 ảnh. Ghi log.

Làm lần lượt v01 → v02 → v04 → v05 → v06.

## DỪNG ⇒ ghi `resume.md` (đã làm gì, chưa làm gì, nguyên văn popup/lỗi)
- Gặp trang đăng nhập, captcha hoặc 2FA.
- Gặp giới hạn gói, hoặc màn nâng cấp/thanh toán.
- Popup lạ. Không bao giờ chọn "always allow".
- Upload thất bại 2 lần.
- Không thấy lựa chọn Notify Me.
- Sắp chạm channel khác.

## Trả lời cuối: `final.md` + in ra terminal
- Mỗi bài: lịch đã đặt, chế độ (Notify Me), số ảnh, trạng thái trong Queue.
- Ảnh chụp trang Queue: `queue.png` (hoặc .jpg).
- Mọi điểm lệch so với brief.

```
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT
Summary: …
Concerns/Blockers: …
```
