# v2 week-1 posts: how to rebuild

From the repo root `/Users/phamnhuphong/Git/ai-pose`:

1. Tests (renderer + duplicate checker): `python3 -m pytest marketing/tiktok/v2/tests -q`
2. Render a post: `python3 marketing/tiktok/v2/render_v2.py marketing/tiktok/v2/v01` → `v01/out/01.png …` (style from `plans/261208-tiktok-content-v2/style.md`; `text_top` per slide in `slides.json`, default 330, v01/v03–v06 use 1000 so the text does not cover faces)
3. Text check: `python3 marketing/tiktok/v2/check_unique.py` → must print `check_unique: 0 errors`
4. Contact sheet: `python3 marketing/tiktok/v2/make_sheet.py` → `sheet-week1.jpg`, `sheet-week1-small.jpg`

Photos: v01, v02, v04, v05, v06 are real Pexels photos (`raw/NN.jpg`, originals; ids and authors in each `CREDITS.md`). v03 is Higgsfield (`v03/GEN.md`).

5. Text vs subject: every slide in `slides.json` has `text_top` and `avoid` boxes (face + body part of the tip, estimated by hand on a 100 px grid); `check_unique.py` fails if the text block touches an `avoid` box or `text_top` is outside 200..1450.
6. Duplicate photos: `python3 marketing/tiktok/v2/check_photo_dupes.py` (dHash 16×16, flag distance ≤24 of 256). Result 2026-12-08: 36 v2 photos vs 162 earlier images (b*/raw, r0*/raw, ai-pose-appstore assets) and each other → 0 duplicates. Control: a 4× downscaled, brightened, re-compressed copy of v01/01 scores distance 3; unrelated photos score ~120.

## Ảnh local (không vào git)
Ảnh không nằm trong git (`marketing/tiktok/.gitignore`). Bản gốc nằm trên máy chủ tại `/Users/phamnhuphong/Git/ai-pose/marketing/tiktok/v2/`:
- `vNN/raw/` ảnh gốc (Pexels v01, v02, v04–v06; Higgsfield v03, đã bỏ)
- `vNN/out/` slide đã render, `sheet-week1.jpg` và `sheet-week1-small.jpg`

Máy khác hoặc worktree mới: copy `v2/vNN/raw/` từ đường dẫn trên, hoặc tải lại theo id trong `vNN/CREDITS.md`. Render lại từ thư mục gốc repo:
`python3 marketing/tiktok/v2/render_v2.py marketing/tiktok/v2/v01` (lặp cho v02, v04–v06), rồi `python3 marketing/tiktok/v2/make_sheet.py`.
