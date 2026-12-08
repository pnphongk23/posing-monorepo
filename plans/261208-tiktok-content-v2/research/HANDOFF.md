# HANDOFF — AP-005 v2 B1 (cập nhật 01:40 VN)

## Đã xong (đều trong plans/261208-tiktok-content-v2/)
- `research/viral-list.md`: 8 bài, đủ view/like/save/ngày/trung vị kênh/hệ số (sinh bởi `research/build_viral_list.py` từ cache yt-dlp trong /tmp/apr).
- `templates.json`: 4 template (pose-list-tips, before-after-fix, duo-pose-ideas, camera-shy-tricks), json.tool OK, source_posts đã cập nhật.
- `hooks.md`: 4×10 hook, `research/count_hooks.py` → ALL OK, tối đa 9 từ.
- `style.md` + `research/style-demo.png` (+ `style_demo.py`).
- `research/alex-notes.md`: 14 điểm khác giữa 3 bài gốc và bản tóm tắt cũ.
- `research/ref/<id>/` ảnh slide nội bộ, có .gitignore.

## Hạn chế đã biết
- Không tìm được slideshow before/after viral trong 6 tháng. Template before-after-fix suy ra từ 2 video người thật ❌/✅ của @lookgoodinphotos (4.8× và 6.9× likes).
- Pose một người chỉ 3/8 bài (nalilychav ×2, styledby_taiwo); 5/8 là pose đôi.
- Trung vị kênh lấy từ 12 bài gần nhất (listing chỉ 14 bài), không phải quanh ngày đăng.
- Hệ số hamadabentoten vô nghĩa (kênh gần 0 tương tác).
- TikTok trả slideshow dạng video; nhận diện qua khung hình, số slide lấy từ khung hình.

## Link và số liệu (views / likes / saves / ngày / hệ số likes · saves)
1. duc.newyen/7665782383077018913: 1.5M / 160,100 / 51,341 / 2026-07-24 / 6.0× · 9.5×
2. duc.newyen/7707217868747722016: 1.0M / 138,900 / 46,542 / 2026-11-12 / 5.2× · 8.6×
3. christof.lv/7710931086712245536: 341.7K / 56,300 / 17,274 / 2026-11-22 / 55.7× · 56.5×
4. christof.lv/7713586561337658657: 446.4K / 80,600 / 17,056 / 2026-11-29 / 79.7× · 55.8×
5. hamadabentoten/7704362413264506120: 1.9M / 157,200 / 39,435 / 2026-11-05 / >1000× (vô nghĩa)
6. styledby_taiwo/7676184711462522120 (một người): 65.7K / 6,071 / 1,525 / 2026-08-21 / 16.6× · 56.5×
7. nalilychav/7679470423905455390 (một người): 3.5M / 294,500 / 132,110 / 2026-08-29 / 449× · 465×
8. nalilychav/7676872818121887007 (một người): 677.5K / 70,100 / 32,978 / 2026-08-22 / 107× · 116×
Tham chiếu before/after (video, không phải slideshow): lookgoodinphotos 7704113228091100430 (104.9K / 2,875 / 760, 4.8× · 7.2×), 7702233330309221662 (231.2K / 4,111 / 1,111, 6.9×).

## Bước kế tiếp (nếu còn thời gian)
- Tìm thêm slideshow before/after thật và pose một người; thêm vào `POSTS` trong `build_viral_list.py`, chạy lại `cd research; python3 -I build_viral_list.py > ../viral-list.md`, cập nhật `source_posts`.
- Cách lấy số: `/tmp/apr/page.py` (curl) hoặc `/tmp/apr/cls.py` (yt-dlp -J); nếu /tmp mất thì dùng lại yt-dlp trong venv của marketing/tools/social.

## B3 — 6 bài tuần 1 (cập nhật 01:55 VN): XONG, chờ TL duyệt
- Bài: `marketing/tiktok/v2/v01…v06/` (slides.json, raw/, out/01–06.png, caption.txt, CREDITS.md, post.json). Ảnh ghép: `marketing/tiktok/v2/sheet-week1.jpg` (+ `sheet-week1-small.jpg`, 1600 px).
- Code: `render_v2.py`, `check_unique.py`, `make_sheet.py`, `tests/test_render_v2.py` (19 test xanh). `BUILD.md` có lệnh chạy lại.
- AI: chỉ v03 (6/6 slide Higgsfield gpt_image_2_5, 6 lượt gen trên budget 8; chi tiết v03/GEN.md). v01, v02, v04, v05, v06 là ảnh thật Pexels, mỗi ảnh một bài.
- Lệch style.md: `text_top` theo slide (mặc định 330). v01, v03–v06 dùng 1000 vì y=330 đè mặt ở ảnh toàn thân (24/36 slide). v02 giữ 330.
- Chạy lại: `python3 -m pytest marketing/tiktok/v2/tests -q; python3 marketing/tiktok/v2/check_unique.py; for p in v01 v02 v03 v04 v05 v06; do python3 marketing/tiktok/v2/render_v2.py marketing/tiktok/v2/$p; done; python3 marketing/tiktok/v2/make_sheet.py`

## B3 vòng 2 (cập nhật 02:25 VN): XONG
- Chữ theo vùng trống: mỗi slide có `text_top` + `avoid`, `check_unique.py` kiểm giao; style.md đã sửa. v03: 2 ảnh "trước" gen lại (8/8 lượt gen, hết budget). v02/06 đổi ảnh Pexels 32135018. Caption bỏ "link in bio". `check_photo_dupes.py` 0 trùng (kết quả trong BUILD.md). Sheet mới đã render.
- Chạy lại: xem BUILD.md.
