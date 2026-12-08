# Packet Dev-05 · AP-005 v2 B1: phân tích slideshow viral thật → khuôn JSON + hook

Đọc trước:
- `~/.claude/paseo-ops/dev.md`
- `plans/261208-tiktok-content-v2/plan.md`: 6 lỗi của bộ cũ.
- `plans/261129-social-tooling/alex-slideshow-technique.md`, và **đọc cả bài gốc**:
  - https://x.com/alexcooldev/status/2061841430684016678
  - https://x.com/alexcooldev/status/2047715075457507452
  - https://x.com/alexcooldev/status/2044820024695947654

  Cách đọc: tavily_extract / WebFetch, hoặc `node marketing/tools/x-read.mjs` ở worktree `../ai-pose-ap005` nếu đã có phiên. KHÔNG login X.

  Điểm nào bài gốc khác bản tóm tắt thì ghi vào `research/alex-notes.md`.
- Bộ cũ cần tránh lặp lại: `marketing/tiktok/r-sheet.jpg`.

## Việc
1. **Tìm 5–10 slideshow (photo carousel) viral THẬT, đăng trong 6 tháng gần đây**, ngách: pose ideas, photo/poses for instagram, how to pose, photo ideas.
   - Viral = lượt lưu và lượt thích vượt hẳn mức thường của chính kênh đó (≥5× trung vị 8–12 bài gần nhất).
   - Công cụ:
     - `marketing/tools/tiktok_ingest.py` ở `../ai-pose-ap005` (yt-dlp; đọc README của nó), hoặc yt-dlp trực tiếp.
     - Tìm ứng viên bằng tavily/web search ("tiktok pose ideas photo carousel"…), hashtag pages, các kênh trong `plans/261129-social-tooling/sources-candidates.yaml`.
   - Cần lấy được số liệu thật: view, like, **save (collect)**, comment, ngày đăng, kèm trung vị của kênh.
   - Tải ảnh slide về `plans/261208-tiktok-content-v2/research/ref/<id>/` để phân tích. Đây là tham chiếu nội bộ, không commit, không đăng lại.
2. **`research/viral-list.md`**, mỗi bài một mục:
   - link, kênh, số liệu và hệ số so với trung vị kênh;
   - số slide, chữ từng slide (nguyên văn);
   - cách trình bày: font, cỡ, viền/bóng, vị trí chữ, ảnh thật hay AI;
   - caption và hashtag;
   - nhạc nếu biết;
   - vì sao người ta lưu.
3. **`templates.json`**: 3–5 khuôn rút từ nhiều mẫu, không chép một mẫu.
   - Bắt buộc có: 1 khuôn **danh sách dáng** (mỗi slide 1 dáng + 1 mẹo), 1 khuôn **before/after** (ảnh trước hỏng thật).
   - Mỗi khuôn: `id`, `name`, `source_posts` (link), `slide_count`, `caption_template`, `hashtags` (≤4), và `slides[]` gồm `slide_number`, `role`, `text_template`, `visual_style_notes`, `image_source` (real|ai|app_screenshot), `image_prompt_template`.
   - Khuôn chỉ được có app ở **1 slide** (ảnh màn hình thật) hoặc chỉ ở caption.
4. **`hooks.md`**: mỗi khuôn 10 biến thể hook.
   - Hook slide 1 VÀ hook cho các slide giữa: mỗi slide là một hook.
   - Dưới 12 từ, giọng nói chuyện, tiếng Anh.
   - Không dùng "step 2", không quảng cáo app.
5. **`style.md`**: đề xuất 1 style cố định cho kênh, rút từ mẫu viral: font (có sẵn trên máy hoặc font free license), cỡ, màu chữ, viền/bóng, vùng đặt chữ, khổ 1080×1920 hay 1080×1350. Kèm 1 ảnh demo `research/style-demo.png` (1 slide, dùng ảnh Pexels), làm bằng PIL trong `research/`. KHÔNG sửa `render_slides.py`.

## Cấm
- Đăng bài, login (TikTok/X/Buffer), đọc secret.
- Chạy Add Pose / Higgsfield (chưa cần ở bước này).
- Sửa code ngoài `plans/261208-tiktok-content-v2/`.
- Commit, push.
- pkill -f / pgrep -f / killall.

## Được sửa
`plans/261208-tiktok-content-v2/**`.

## Gate / bằng chứng nộp
- `viral-list.md` có ≥5 bài với link mở được, số liệu save thật và hệ số so với kênh. Không lấy được save thì ghi rõ lý do, không bịa.
- `templates.json` parse được (`python3 -m json.tool`) và đủ trường.
- `hooks.md`: 10 hook/khuôn, mỗi hook < 12 từ (chạy đếm từ, dán kết quả).
- `style-demo.png`.

Handback ≤15 dòng, kết thúc bằng:
```
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT
Summary: …
Concerns/Blockers: …
```
