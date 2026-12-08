"""Draws one demo slide for the proposed channel style (see ../research/style.md). Not the production renderer."""
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import sys

W, H = 1080, 1920
FONT = ("/System/Library/Fonts/Avenir Next.ttc", 8)  # Avenir Next Heavy
SIZE = 92
FILL = (255, 255, 255)
STROKE = (12, 12, 12)
STROKE_W = 9
LINE_GAP = 1.12
TEXT_W = 900            # max text width, centred
TEXT_TOP = 330          # top of the text block; safe zone is y 220..1400

def cover(im, w, h):
    s = max(w / im.width, h / im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    x, y = (im.width - w) // 2, (im.height - h) // 2
    return im.crop((x, y, x + w, y + h))

def wrap(draw, text, font, max_w):
    lines, cur = [], ""
    for word in text.split():
        t = f"{cur} {word}".strip()
        if draw.textlength(t, font=font) > max_w and cur:
            lines.append(cur); cur = word
        else:
            cur = t
    return lines + [cur]

def render(src, text, out):
    base = cover(Image.open(src).convert("RGB"), W, H)
    font = ImageFont.truetype(FONT[0], SIZE, index=FONT[1])
    draw = ImageDraw.Draw(base)
    lines = wrap(draw, text, font, TEXT_W)
    # soft shadow under the text, no dark band
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    y = TEXT_TOP
    for ln in lines:
        x = (W - sd.textlength(ln, font=font)) / 2
        sd.text((x, y + 8), ln, font=font, fill=(0, 0, 0, 150), stroke_width=STROKE_W, stroke_fill=(0, 0, 0, 150))
        y += SIZE * LINE_GAP
    shadow = shadow.filter(ImageFilter.GaussianBlur(10))
    base = Image.alpha_composite(base.convert("RGBA"), shadow).convert("RGB")
    draw = ImageDraw.Draw(base)
    y = TEXT_TOP
    for ln in lines:
        x = (W - draw.textlength(ln, font=font)) / 2
        draw.text((x, y), ln, font=font, fill=FILL, stroke_width=STROKE_W, stroke_fill=STROKE)
        y += SIZE * LINE_GAP
    base.save(out)

if __name__ == "__main__":
    render(sys.argv[1], sys.argv[2], sys.argv[3])
