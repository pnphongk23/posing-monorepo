# TL handoff: AP-005 v2 (2026-12-08 04:40 VN, trước khi CEO dừng mọi agent lúc 05:00)

TL f0ef6b7c. Dev-05 e78a2f73 (sonnet, top-level), việc đã xong, đang idle.

## Trạng thái
| Bước | Kết quả |
|---|---|
| B1 | XONG: `viral-list.md` (8 bài viral thật, có số liệu và hệ số), `templates.json` (4 khuôn), `hooks.md` (40 hook), `style.md`, `research/alex-notes.md`. Đã báo PM kèm số liệu từng link |
| B2 | XONG: TL duyệt khuôn, chọn 6 bài (`packet-dev-05b-week1.md`) |
| B3 | XONG, qua 2 vòng review. `marketing/tiktok/v2/v01…v06` + `sheet-week1.jpg` / `sheet-week1-small.jpg`. TL tự chạy lại: pytest 25/25, check_unique 0 lỗi, trùng ảnh 0 (`check_photo_dupes.py`). Lệnh chạy lại trong `marketing/tiktok/v2/BUILD.md` |
| B4 | ĐANG CHỜ CHỦ: đã gửi PM ảnh ghép (NEEDS_DECISION 02:00) |
| B5 | Chưa làm |

Chi tiết Dev: `research/HANDOFF.md`.

## Chủ cần quyết
1. Duyệt 6 bài v01–v06?
2. v03 dùng ảnh AI (Higgsfield gpt_image_2_5, đã hết 8/8 lượt gen): bật nhãn AIGC, hay bỏ v03? Mặc định: giữ lại v03, đăng 5 bài ảnh thật Pexels.

## Bước kế sau khi chủ duyệt
- Đăng qua **Buffer, chế độ Notify Me** (nháp). Chủ tự chọn nhạc rồi bấm đăng trong app TikTok, 2 bài/ngày.
- Chủ 2026-12-08: dùng Buffer, KHÔNG Postiz cho tới khi chủ confirm.
- Driver: `claude --chrome` như `../261129-social-tooling/buffer-driver/DRIVER-BRIEF.md`, đổi Automatic → Notify Me.
- Commit `marketing/tiktok/v2` + `plans/261208-tiktok-content-v2` lên nhánh `feat/ap005-social-tooling` (worktree `../ai-pose-ap005`), giao Dev; KHÔNG push.
- Thước đo sau 2 tuần: lượt lưu/bài.

## Lưu ý
- Hạn chế còn lại:
  - Vùng `avoid` của chữ được ước bằng tay, không có detector.
  - v03 slide 4: người trông hơi đầy đặn hơn ở các slide khác.
  - Chưa có slideshow before/after viral thật trong 6 tháng làm nguồn.
- Ảnh Pexels lấy qua endpoint tìm kiếm web (không phải API key), license Pexels; credit ở `CREDITS.md`.
- TL session c95bddf2 đã compact 3 lần. Lần compact thứ 4 thì handoff ngay theo `~/.paseo/ops/handoffs/auto-compact/`.
