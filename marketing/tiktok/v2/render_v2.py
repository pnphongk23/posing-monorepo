"""v2 slide renderer: slides.json + raw photos -> out/NN.png (1080x1920).

Style is fixed by plans/261208-tiktok-content-v2/style.md: Avenir Next Heavy 92 px, white text, 9 px near-black
stroke, soft blurred shadow, text block top at y=330, 90 px side margin, no dark band, nothing but the hook on the photo.

Usage: python3 marketing/tiktok/v2/render_v2.py marketing/tiktok/v2/v01 [more post dirs]
slides.json: [{"image": "raw/01.jpg", "text": "hook", "text_top": 330 (optional)}, ...]  (image path relative to the post dir)
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

W, H = 1080, 1920
FONTS = [("/System/Library/Fonts/Avenir Next.ttc", 8)]  # Avenir Next Heavy; Montserrat ExtraBold elsewhere
FALLBACK = "/Library/Fonts/Montserrat-ExtraBold.ttf"
SIZE = 92
FILL = (255, 255, 255)
STROKE = (12, 12, 12)
STROKE_W = 9
LINE_GAP = 1.12
TEXT_W = 900
TEXT_TOP = 330
SAFE_TOP, SAFE_BOTTOM = 200, 1650   # TikTok UI covers the rest; text_top itself is limited to 200..1450 by check_unique


def load_font():
    for path, idx in FONTS:
        if Path(path).exists():
            return ImageFont.truetype(path, SIZE, index=idx)
    return ImageFont.truetype(FALLBACK, SIZE)


def cover(im, w=W, h=H):
    s = max(w / im.width, h / im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    x, y = (im.width - w) // 2, (im.height - h) // 2
    return im.crop((x, y, x + w, y + h))


def grade(im):
    """Mild shared grade so the set sits in one tone: a touch more contrast, a touch less saturation, slightly warm."""
    im = ImageEnhance.Contrast(im).enhance(1.05)
    im = ImageEnhance.Color(im).enhance(0.94)
    r, g, b = im.split()
    r = r.point(lambda v: min(255, v + 4))
    b = b.point(lambda v: max(0, v - 4))
    return Image.merge("RGB", (r, g, b))


_grade = grade


def wrap_lines(text, font=None):
    font = font or load_font()
    lines, cur = [], ""
    for word in text.split():
        trial = f"{cur} {word}".strip()
        if font.getlength(trial) > TEXT_W and cur:
            lines.append(cur)
            cur = word
        else:
            cur = trial
    return lines + [cur] if cur else lines


def text_block(text, text_top=TEXT_TOP):
    """(x0, y0, x1, y1) of the text block incl. stroke: widest wrapped line, centred, from text_top down."""
    font = load_font()
    lines = wrap_lines(text, font)
    width = max(font.getlength(l) for l in lines) + 2 * STROKE_W
    x0 = (W - width) / 2
    return round(x0), round(text_top), round(x0 + width), round(text_top + len(lines) * SIZE * LINE_GAP)


def render_slide(src, text, out, grade=True, text_top=TEXT_TOP):
    """text_top: y of the text block. Default 330; slides whose subject's face sits there pass a lower value."""
    font = load_font()
    lines = wrap_lines(text, font)
    bottom = text_top + len(lines) * SIZE * LINE_GAP
    if text_top < SAFE_TOP or bottom > SAFE_BOTTOM:
        raise ValueError(f"text block y {text_top}..{bottom:.0f} leaves the safe zone {SAFE_TOP}..{SAFE_BOTTOM}: {text!r}")
    base = cover(Image.open(src).convert("RGB"))
    if grade:
        base = _grade(base)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    y = text_top
    for ln in lines:
        sd.text(((W - font.getlength(ln)) / 2, y + 8), ln, font=font, fill=(0, 0, 0, 150),
                stroke_width=STROKE_W, stroke_fill=(0, 0, 0, 150))
        y += SIZE * LINE_GAP
    shadow = shadow.filter(ImageFilter.GaussianBlur(10))
    base = Image.alpha_composite(base.convert("RGBA"), shadow).convert("RGB")
    draw = ImageDraw.Draw(base)
    y = text_top
    for ln in lines:
        draw.text(((W - font.getlength(ln)) / 2, y), ln, font=font, fill=FILL,
                  stroke_width=STROKE_W, stroke_fill=STROKE)
        y += SIZE * LINE_GAP
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    base.save(out)


def render_post(post_dir):
    post_dir = Path(post_dir)
    slides = json.loads((post_dir / "slides.json").read_text())
    for i, s in enumerate(slides, 1):
        if not s.get("text", "").strip():
            raise ValueError(f"{post_dir.name} slide {i}: empty text (every slide needs a hook)")
    for i, s in enumerate(slides, 1):
        render_slide(post_dir / s["image"], s["text"], post_dir / "out" / f"{i:02d}.png",
                     text_top=s.get("text_top", TEXT_TOP))


if __name__ == "__main__":
    for d in sys.argv[1:]:
        render_post(d)
        print("rendered", d)
