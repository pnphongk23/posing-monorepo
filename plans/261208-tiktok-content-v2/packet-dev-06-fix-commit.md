# Packet Dev-06 · AP-005 v2: sửa chữ cho khớp dáng + commit

Chủ đã duyệt 6 bài tuần 1 (2026-12-08, "Duyệt nhé"). v03 giữ lại, KHÔNG sửa, không đăng.
Đọc trước: `~/.claude/paseo-ops/dev.md`, `plans/261208-tiktok-content-v2/research/HANDOFF.md`, `marketing/tiktok/v2/BUILD.md`.

## 1. Chữ phải khớp đúng dáng trong ảnh (lỗi PM bắt được)
- v01 slide cuối (06) ghi "Turn sideways, hand in hair, chin down", nhưng người mẫu vịn tay vào kính, không đưa tay lên tóc. Đổi câu cho khớp dáng thật trong ảnh, ví dụ kiểu "Turn sideways and rest one hand on the glass", hoặc đổi ảnh.
- **Rà toàn bộ slide của v01, v02, v04, v05, v06.** Mở từng ảnh `raw/` ở cỡ đủ lớn. Với mỗi slide, ghi vào `marketing/tiktok/v2/TEXT-AUDIT.md` một dòng: bài/slide · chữ · dáng thật thấy trong ảnh (tay, chân, đầu, mắt, đạo cụ) · khớp/không · sửa thành gì.
  - Chữ nói một động tác mà ảnh không có (tay ở đâu, nhìn đâu, ngồi/đứng, đạo cụ) thì sửa chữ.
  - Ảnh không thể hiện được mẹo thì đổi ảnh Pexels: không trùng, credit chỉ ghi trong `CREDITS.md`.
- Câu mới phải <12 từ, giọng nói chuyện, không trùng câu khác. Giữ đúng `avoid`/`text_top`: chữ không che mặt và không che bộ phận mà mẹo nói tới.
- Chạy lại: `python3 -m pytest -q marketing/tiktok/v2/tests` (25+ xanh), `check_unique.py` (0 lỗi), `check_photo_dupes.py` nếu đổi ảnh. Render lại các bài có sửa, xuất lại `sheet-week1.jpg` / `-small.jpg`.
- Có thêm được test thì thêm. Ví dụ: `TEXT-AUDIT.md` phải có đủ một dòng cho mỗi slide của 5 bài, và không dòng nào "không khớp". Viết test trước, chạy đỏ.

## 2. Commit (chưa push)
- Nhánh `feat/ap005-social-tooling`, worktree `/Users/phamnhuphong/Git/ai-pose-ap005`. KHÔNG đổi nhánh ở worktree chính.
- Copy sang worktree:
  - `marketing/tiktok/v2/**`: code, tests, slides.json, caption, CREDITS, post.json, out/, sheet, BUILD.md, TEXT-AUDIT.md.
  - `plans/261208-tiktok-content-v2/**`: KHÔNG copy `research/ref/` (ảnh tham chiếu của người khác, đã gitignore).
- Ảnh gen thô/bản gốc lớn: chỉ commit `out/` và `raw/` cần để render lại. File >10 MB thì báo TL.
- Kiểm trước khi commit: `git diff --cached --stat`, grep secret (không key/token, không email/mật khẩu), tổng dung lượng.
- Commit theo luật repo: conventional commit, dòng cuối body `Task AP-005`, không nhắc AI. Ví dụ:
  - `feat(marketing): tiktok week-1 v2 posts from viral slideshow templates`
  - `docs(marketing): viral slideshow research and templates`

  Chia 1–3 commit hợp lý.
- KHÔNG push, KHÔNG merge.

## Cấm
- Sửa v03 hoặc đăng v03.
- Đăng bài, login, đọc secret.
- Sửa `render_slides.py`, r01–r03, b02–b16, app/server.
- pkill -f / pgrep -f / killall.

## Được sửa
`marketing/tiktok/v2/**`, `plans/261208-tiktok-content-v2/**`, và commit vào worktree `ai-pose-ap005` như trên.

## Handback ≤10 dòng cho TL f0ef6b7c-7d5e-4813-b530-d87a176576be (MCP send_agent_prompt, notifyOnFinish false)
Gồm:
- số slide đã sửa (liệt kê);
- đường dẫn ảnh slide v01 đã sửa;
- test, check_unique;
- commit hash + `--stat` tóm tắt.

```
Status: …
Summary: …
Concerns/Blockers: …
```
