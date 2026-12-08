"""Build raw slide images + slides.json for a "saved photo -> recreate it" post.

Usage: python3 marketing/tiktok/r01/build.py <post_dir> [--s3 PNG] [--s4 PNG] [--s5 PNG]
Reads <post_dir>/post.json, writes <post_dir>/raw/*.png and <post_dir>/slides.json.
Then render the text overlays with: python3 marketing/tiktok/render_slides.py <post_dir>

--s3/--s5 take a generated 4:5 photo (placed under the text band); --s4 takes the composed camera
screenshot (compose_camera_slide.py output, shown as a phone screen); S5 also gets the
reference photo as a small inset in the bottom-right corner.
Shared by r01/r02/r03; it lives here because only r0N/ is writable for this task.
"""
import json
import sys
import textwrap
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageEnhance

W, H = 1080, 1920
TEXT_BAND = 640  # S1/S2: top band kept free of faces for the text overlay
FONT = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"


def font(size):
    return ImageFont.truetype(FONT, size)


def focus_crop(img, tw, th, cx, cy):
    """Largest tw:th crop centred on the (cx, cy) fractions, resized to tw x th."""
    aspect = tw / th
    cw, ch = (img.height * aspect, img.height) if img.width / img.height > aspect else (img.width, img.width / aspect)
    left = min(max(cx * img.width - cw / 2, 0), img.width - cw)
    top = min(max(cy * img.height - ch / 2, 0), img.height - ch)
    return img.crop((round(left), round(top), round(left + cw), round(top + ch))).resize((tw, th), Image.LANCZOS)


def blurred_backdrop(img, cx, cy):
    back = focus_crop(img, W, H, cx, cy).filter(ImageFilter.GaussianBlur(36))
    return ImageEnhance.Brightness(back).enhance(0.45)


def load(post, spec):
    return Image.open(post / spec["file"]).convert("RGB"), spec["cx"], spec["cy"]


def build_grid(post, cfg):
    main, mcx, mcy = load(post, cfg["main"])
    canvas = blurred_backdrop(main, mcx, mcy)
    cell_w, cell_h = W // 2, (H - TEXT_BAND) // 2
    for i, spec in enumerate([cfg["main"]] + cfg["subs"]):
        img, cx, cy = load(post, spec)
        cell = focus_crop(img, cell_w, cell_h, cx, cy)
        canvas.paste(cell, ((i % 2) * cell_w, TEXT_BAND + (i // 2) * cell_h))
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((W // 2 - 3, TEXT_BAND, W // 2 + 3, H), fill=(16, 16, 16))
    draw.rectangle((0, TEXT_BAND + cell_h - 3, W, TEXT_BAND + cell_h + 3), fill=(16, 16, 16))
    return canvas


def draw_credit(canvas, credit):
    draw = ImageDraw.Draw(canvas)
    f = font(30)
    draw.text((36, H - 330), credit, font=f, fill="white", stroke_width=4, stroke_fill="black")


def build_main(post, cfg):
    main, cx, cy = load(post, cfg["main"])
    canvas = blurred_backdrop(main, cx, cy)
    canvas.paste(focus_crop(main, W, H - TEXT_BAND, cx, cy), (0, TEXT_BAND))
    draw_credit(canvas, cfg["credit"])
    return canvas


def wrapped(draw, text, f, y, max_w, fill, line_h, x_center=W // 2):
    chars = max(10, int(max_w / (f.size * 0.52)))
    for line in textwrap.wrap(text, width=chars):
        draw.text((x_center - draw.textlength(line, font=f) / 2, y), line, font=f, fill=fill)
        y += line_h
    return y


def placeholder(label, need, inset=None):
    canvas = Image.new("RGB", (W, H), (138, 138, 138))
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, W, 130), fill=(255, 214, 0))
    banner = "PLACEHOLDER — chờ ảnh iPhone thật"
    draw.text(((W - draw.textlength(banner, font=font(46))) / 2, 40), banner, font=font(46), fill="black")
    y = wrapped(draw, label, font(60), 780, W - 160, "black", 76)
    wrapped(draw, need, font(46), y + 30, W - 200, (30, 30, 30), 62)
    if inset is not None:
        w, h = 280, 498
        x, y0 = 650, 1180
        draw.rectangle((x - 8, y0 - 8, x + w + 8, y0 + h + 8), fill="white")
        canvas.paste(inset.resize((w, h), Image.LANCZOS), (x, y0))
    return canvas


def below_band(real):
    """Generated photo (4:5) under the blurred text band, like S2 but without a credit line."""
    img = Image.open(real).convert("RGB")
    canvas = blurred_backdrop(img, 0.5, 0.5)
    canvas.paste(focus_crop(img, W, H - TEXT_BAND, 0.5, 0.5), (0, TEXT_BAND))
    return canvas


def with_inset(real, inset):
    canvas = below_band(real)
    w, h = 280, 498
    x, y0 = 650, 1180
    ImageDraw.Draw(canvas).rectangle((x - 8, y0 - 8, x + w + 8, y0 + h + 8), fill="white")
    canvas.paste(inset.resize((w, h), Image.LANCZOS), (x, y0))
    return canvas


PHONE_TOP, PHONE_H = 560, 1320  # S4: the camera screenshot sits below the text band on a blurred backdrop


def phone_screen(real):
    shot = Image.open(real).convert("RGB")
    phone_w = round(shot.width * PHONE_H / shot.height)
    canvas = blurred_backdrop(shot, 0.5, 0.45)
    screen = shot.resize((phone_w, PHONE_H), Image.LANCZOS)
    corner = Image.new("L", screen.size, 0)
    ImageDraw.Draw(corner).rounded_rectangle((0, 0, *screen.size), radius=64, fill=255)
    x = (W - phone_w) // 2
    ImageDraw.Draw(canvas).rounded_rectangle((x - 5, PHONE_TOP - 5, x + phone_w + 5, PHONE_TOP + PHONE_H + 5), radius=68, fill=(236, 236, 236))
    canvas.paste(screen, (x, PHONE_TOP), corner)
    return canvas


def main(post_dir, real):
    post = Path(post_dir)
    cfg = json.loads((post / "post.json").read_text())
    raw = post / "raw"
    raw.mkdir(exist_ok=True)
    s = cfg["slides"]

    build_grid(post, cfg).save(raw / "s1.png")
    build_main(post, cfg).save(raw / "s2.png")
    Image.new("RGB", (W, H), (20, 20, 22)).save(raw / "s6.png")

    main_img, cx, cy = load(post, cfg["main"])
    inset = focus_crop(main_img, 280, 498, cx, cy)
    needs = cfg["need"]
    images = {1: "raw/s1.png", 2: "raw/s2.png", 6: "raw/s6.png"}
    for n in (3, 4, 5):
        if n in real:
            out = {3: below_band, 4: phone_screen}.get(n, lambda path: with_inset(path, inset))(real[n])
            out.save(raw / f"s{n}.png")
            images[n] = f"raw/s{n}.png"
        else:
            name = f"s{n}-placeholder.png"
            placeholder(f"S{n} · cần chụp", needs[str(n)], inset if n == 5 else None).save(raw / name)
            images[n] = f"raw/{name}"

    slides = [{"image": images[n], "text": s[str(n)]["text"], **({"sub": s[str(n)]["sub"]} if "sub" in s[str(n)] else {})} for n in range(1, 7)]
    (post / "slides.json").write_text(json.dumps(slides, ensure_ascii=False, indent=2) + "\n")
    print(f"built {len(slides)} slides for {post}")


if __name__ == "__main__":
    args = sys.argv[1:]
    real = {n: args[args.index(f"--s{n}") + 1] for n in (3, 4, 5) if f"--s{n}" in args}
    main(args[0], real)
