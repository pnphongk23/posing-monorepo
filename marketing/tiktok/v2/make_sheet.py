"""Contact sheet: one row per post (v01..v06), one column per slide. Writes sheet-week1.jpg and sheet-week1-small.jpg (<=1600 px wide).
Usage: python3 marketing/tiktok/v2/make_sheet.py"""
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
POSTS = sorted(p.name for p in HERE.glob("v0*") if (p / "out").is_dir())
TW, TH, G = 360, 640, 6

cols = max(len(list((HERE / p / "out").glob("*.png"))) for p in POSTS)
sheet = Image.new("RGB", (cols * TW + (cols + 1) * G, len(POSTS) * TH + (len(POSTS) + 1) * G), "white")
for r, p in enumerate(POSTS):
    for c, f in enumerate(sorted((HERE / p / "out").glob("*.png"))):
        im = Image.open(f).convert("RGB").resize((TW, TH), Image.LANCZOS)
        sheet.paste(im, (G + c * (TW + G), G + r * (TH + G)))
sheet.save(HERE / "sheet-week1.jpg", quality=88)
w = 1600
sheet.resize((w, round(sheet.height * w / sheet.width)), Image.LANCZOS).save(HERE / "sheet-week1-small.jpg", quality=85)
print(sheet.size, POSTS)
