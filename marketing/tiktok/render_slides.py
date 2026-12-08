"""Render TikTok slideshow slides: crop raw images to 1080x1920 and bake text overlays.

Usage: python3 render_slides.py <post_dir>
Expects <post_dir>/slides.json: [{"image": "raw/s1.png", "text": "...", "sub": "optional"}, ...]
Writes <post_dir>/out/01.png, 02.png, ...
"""
import json
import sys
import textwrap
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

W, H = 1080, 1920
FONT_CANDIDATES = [
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
]


def load_font(size):
    for path in FONT_CANDIDATES:
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def cover_crop(img):
    scale = max(W / img.width, H / img.height)
    img = img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)
    left, top = (img.width - W) // 2, (img.height - H) // 2
    return img.crop((left, top, left + W, top + H))


def draw_lines(draw, lines, font, y, line_h, stroke):
    for line in lines:
        x = (W - draw.textlength(line, font=font)) / 2
        draw.text((x, y), line, font=font, fill="white", stroke_width=stroke, stroke_fill="black")
        y += line_h
    return y


def draw_caption(img, text, sub=None):
    draw = ImageDraw.Draw(img)
    lines = textwrap.wrap(text, width=24)
    # Upper third keeps text clear of TikTok's bottom caption and right-side buttons.
    y = int(H * 0.2) - len(lines) * 84 // 2
    y = draw_lines(draw, lines, load_font(64), y, 84, 6)
    if sub:
        draw_lines(draw, textwrap.wrap(sub, width=34), load_font(44), y + 16, 60, 5)
    return img


def main(post_dir):
    post = Path(post_dir)
    slides = json.loads((post / "slides.json").read_text())
    out = post / "out"
    out.mkdir(exist_ok=True)
    for i, slide in enumerate(slides, 1):
        img = cover_crop(Image.open(post / slide["image"]).convert("RGB"))
        draw_caption(img, slide["text"], slide.get("sub")).save(out / f"{i:02d}.png")
    print(f"rendered {len(slides)} slides -> {out}")


if __name__ == "__main__":
    main(sys.argv[1])
