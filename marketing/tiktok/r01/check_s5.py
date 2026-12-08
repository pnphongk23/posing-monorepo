"""Overlay the real outline on a generated S5 the way the app draws it (white, 50%, uniform scale).

Usage: python3 marketing/tiktok/r01/check_s5.py <post_dir> <s5_image> [out.jpg]
Reuses the AP-002 aligner (single uniform scale matching person height, centred on the person bbox).
Writes <post_dir>/check-s5-outline.jpg by default: left = generated photo, right = photo + outline.
Look for: arms/legs/torso direction of the line art lying on the person's limbs.
"""
import sys
import tempfile
from pathlib import Path

from PIL import Image

APPSTORE_SCRIPTS = Path(__file__).resolve().parents[3].parent / "ai-pose-appstore/marketing/appstore/scripts"
sys.path.insert(0, str(APPSTORE_SCRIPTS))
import align_outline as ao  # noqa: E402


def main(post_dir, s5, out=None):
    post = Path(post_dir)
    work = Path(tempfile.mkdtemp(prefix="check-s5-"))
    ao.MASKS = work / "masks"
    name = post.name
    result = ao.align(name, Path(s5), post / "raw" / "outline.png", work, opacity=0.5)
    overlay = Image.open(work / f"{name}-overlay.jpg").convert("RGB")
    photo = Image.open(s5).convert("RGB")
    h = 1100
    photo = photo.resize((round(photo.width * h / photo.height), h))
    overlay = overlay.resize((round(overlay.width * h / overlay.height), h))
    sheet = Image.new("RGB", (photo.width + overlay.width + 12, h), "white")
    sheet.paste(photo, (0, 0))
    sheet.paste(overlay, (photo.width + 12, 0))
    dest = Path(out) if out else post / "check-s5-outline.jpg"
    sheet.save(dest, quality=90)
    print(dest, {k: result[k] for k in ("fit", "scale", "distortsOutline") if k in result})


if __name__ == "__main__":
    main(*sys.argv[1:4])
