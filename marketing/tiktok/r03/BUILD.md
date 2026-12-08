# BUILD — r03 (k-idol airport)

One-time commands, run from the repo root `/Users/phamnhuphong/Git/ai-pose`. `r01/build.py` and the two scripts beside it are shared by r01–r03.

1. Photos: `curl -O https://images.pexels.com/photos/<id>/pexels-photo-<id>.jpeg` for each id in CREDITS.md → `r03/raw/orig/`.
2. Outline (one real Add Pose job on the main photo, E2E account read in-process, nothing printed):
   `python3 marketing/tiktok/r01/outline_job.py new marketing/tiktok/r03 marketing/tiktok/r03/raw/ref.jpg "<name>" "<tags>"` → `r03/raw/outline.png`
   (`ref.jpg` is the S2-framed crop of the main photo.)
3. Generated photos: see GEN.md (prompts: same person / place / outfit as the reference; S5 = exact pose, S3 = stiff pose, S4 = near-matching pose, further back, 9:16).
4. S5 outline check: `python3 marketing/tiktok/r01/check_s5.py marketing/tiktok/r03 marketing/tiktok/r03/raw/gen/s5-a.png` → `r03/check-s5-outline.jpg`
5. Camera chrome: `marketing/tiktok/_camera/sim-camera.png` = Maestro screenshot of the Camera screen on sim CF871F97 (1178×2556).
6. S4 screen: `python3 marketing/tiktok/compose_camera_slide.py marketing/tiktok/r03/raw/gen/<s4 file>.png marketing/tiktok/r03/raw/outline.png marketing/tiktok/r03/raw/s4-camera.png`
7. Slides: `python3 marketing/tiktok/r01/build.py marketing/tiktok/r03 --s3 marketing/tiktok/r03/raw/gen/s3-a.png --s4 marketing/tiktok/r03/raw/s4-camera.png --s5 marketing/tiktok/r03/raw/gen/s5-a.png`
8. Render: `python3 marketing/tiktok/render_slides.py marketing/tiktok/r03` → `r03/out/01.png … 06.png`
9. Tests for step 6: `python3 -m pytest marketing/tiktok/tests -q`

## Ảnh local (không vào git)
Ảnh không nằm trong git (`marketing/tiktok/.gitignore`). Bản gốc nằm trên máy chủ tại `/Users/phamnhuphong/Git/ai-pose/marketing/tiktok/r03/` (`raw/` ảnh gốc và ảnh gen, `out/` slide đã render) và `/Users/phamnhuphong/Git/ai-pose/marketing/tiktok/_camera/sim-camera.png`. Copy các thư mục đó sang máy mới, rồi render lại: `python3 marketing/tiktok/render_slides.py marketing/tiktok/r03` (cần `raw/` đủ như bước 7 ở trên).
Bản sao thứ hai (cùng ảnh, gồm `raw/s*.png`): `/Users/phamnhuphong/Git/ai-pose-ap005/marketing/tiktok/r03/`.
