"""Compose a TikTok "camera screen" slide from the real simulator camera chrome.

Usage:
  python3 marketing/tiktok/compose_camera_slide.py <preview.png> <outline.png> <out.png>
      [--chrome marketing/tiktok/_camera/sim-camera.png] [--offset DX,DY] [--shrink 0.97]

The simulator has no camera, so its screenshot shows the app chrome on a flat background
(top bar, corner brackets, shutter row). This script puts a person photo behind that chrome
as the live preview (full width, top-aligned) and draws the pose outline over it the way CameraCanvas does:
  - 3:4 frame spanning the full width; the preview outside it is dimmed 65% black;
  - 1pt white 40% hairline on the frame edge;
  - the outline is a white template image at the default 0.5 opacity, ONE uniform scale
    (the app only pinch-zooms, drags and rotates the guide), clipped to the frame.
Chrome pixels are copied from the screenshot unchanged. The outline is aligned to the
person in the preview with the AP-002 aligner logic (height match, bbox centred), then
nudged by --offset/--shrink so the slide shows a "nearly lined up" moment, not a perfect one.
"""
import argparse
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

HERE = Path(__file__).resolve().parent
DEFAULT_CHROME = HERE / "_camera" / "sim-camera.png"
APPSTORE_SCRIPTS = HERE.parents[1].parent / "ai-pose-appstore/marketing/appstore/scripts"

CHROME_TOLERANCE = 3  # max channel deviation from the flat simulator background
DIM_ALPHA = 0.65  # black dim outside the frame (CameraCanvas)
HAIRLINE_ALPHA = 0.40
SCREEN_POINTS_WIDTH = 393  # logical width the screenshot was taken at
OUTLINE_OPACITY = 0.5  # guideOpacity default
FRAME_ASPECT = 4 / 3  # height / width of the 3:4 frame


def chrome_mask(chrome):
    """True where the screenshot differs from the flat background (= app chrome pixels)."""
    background = chrome[0, 0].astype(int)
    deviates = np.abs(chrome.astype(int) - background).max(axis=2) > CHROME_TOLERANCE
    grown = ndimage.binary_dilation(deviates, iterations=1)
    return ndimage.binary_fill_holes(grown)


def find_preview_frame(chrome):
    """(x0, y0, x1, y1) of the 3:4 preview frame, from the four corner brackets.

    The brackets are the four equal-size blobs near the corners of the frame; the frame
    spans the full width and sits one bracket inset outside them.
    """
    background = chrome[0, 0].astype(int)
    deviates = np.abs(chrome.astype(int) - background).max(axis=2) > CHROME_TOLERANCE
    labels, count = ndimage.label(ndimage.binary_dilation(deviates, iterations=2))
    width = chrome.shape[1]
    boxes = []
    for index, box in enumerate(ndimage.find_objects(labels), 1):
        h, w = box[0].stop - box[0].start, box[1].stop - box[1].start
        near_edge = box[1].start < width * 0.1 or box[1].stop > width * 0.9
        if near_edge and 60 <= w <= 100 and abs(w - h) <= 4 and (labels[box] == index).sum() < w * h * 0.5:
            boxes.append((box[1].start, box[0].start, box[1].stop, box[0].stop))
    if len(boxes) != 4:
        raise ValueError(f"expected 4 corner brackets, found {len(boxes)}")
    left = min(b[0] for b in boxes)
    top = min(b[1] for b in boxes)
    bottom = max(b[3] for b in boxes)
    right = max(b[2] for b in boxes)
    # the dilation above grew each blob by 2px on every side
    left, top, bottom, right = left + 2, top + 2, bottom - 2, right - 2
    inset = left
    height = round(width * FRAME_ASPECT)
    y0 = top - inset
    return 0, y0, width, y0 + height


def fit_preview(image, size):
    """Scale to the screen width; when that leaves the screen taller than the photo, pad below
    with a blurred copy (the padded area lies under the dimmed controls, outside the frame)."""
    tw, th = size
    scale = tw / image.width
    resized = image.resize((tw, round(image.height * scale)), Image.LANCZOS)
    if resized.height >= th:
        return resized.crop((0, 0, tw, th))
    backdrop = image.resize((tw // 8, th // 8), Image.LANCZOS).filter(ImageFilter.GaussianBlur(6)).resize((tw, th), Image.BILINEAR)
    backdrop.paste(resized, (0, 0))
    return backdrop


def place_outline(person_box, ink_box, offset=(0, 0), shrink=1.0):
    """One uniform scale matching the person's height, bbox-centred, then a deliberate nudge.

    Returns (scale, tx, ty): outline pixel p lands at p * scale + (tx, ty).
    """
    px0, py0, px1, py1 = person_box
    ox0, oy0, ox1, oy1 = ink_box
    scale = (py1 - py0) / (oy1 - oy0) * shrink
    tx = (px0 + px1) / 2 - (ox0 + ox1) / 2 * scale + offset[0]
    ty = (py0 + py1) / 2 - (oy0 + oy1) / 2 * scale + offset[1]
    return scale, tx, ty


def compose(chrome_img, preview_img, outline_img, person_box, ink_box, offset=(0, 0), shrink=1.0):
    """Returns (slide RGB image, info dict). preview_img must already be the screen size."""
    chrome = np.asarray(chrome_img.convert("RGB"))
    height, width = chrome.shape[:2]
    if preview_img.size != (width, height):
        raise ValueError("preview must be the same size as the chrome screenshot")
    fx0, fy0, fx1, fy1 = find_preview_frame(chrome)

    canvas = np.asarray(preview_img.convert("RGB")).astype(float)
    inside = np.zeros((height, width), bool)
    inside[max(fy0, 0):fy1, fx0:fx1] = True
    canvas[~inside] *= 1 - DIM_ALPHA

    scale, tx, ty = place_outline(person_box, ink_box, offset, shrink)
    ink = outline_img.convert("RGBA").getchannel("A")
    placed = ink.resize((round(ink.width * scale), round(ink.height * scale)), Image.LANCZOS)
    layer = Image.new("L", (width, height), 0)
    layer.paste(placed, (round(tx), round(ty)))
    alpha = np.asarray(layer).astype(float) / 255 * OUTLINE_OPACITY
    alpha[~inside] = 0
    canvas = canvas * (1 - alpha[..., None]) + 255 * alpha[..., None]

    hairline = max(1, round(width / SCREEN_POINTS_WIDTH))
    for rows in (slice(fy0, fy0 + hairline), slice(fy1 - hairline, fy1)):
        canvas[rows, fx0:fx1] = canvas[rows, fx0:fx1] * (1 - HAIRLINE_ALPHA) + 255 * HAIRLINE_ALPHA

    mask = chrome_mask(chrome)
    result = np.where(mask[..., None], chrome, np.clip(canvas + 0.5, 0, 255).astype(np.uint8))
    info = {"frame": (fx0, fy0, fx1, fy1), "sx": scale, "sy": scale, "tx": tx, "ty": ty, "mask": mask}
    return Image.fromarray(result.astype(np.uint8)), info


def segment_person(preview_img):
    """Person bbox in preview pixels, via the AP-002 aligner's rmbg segmentation."""
    sys.path.insert(0, str(APPSTORE_SCRIPTS))
    import align_outline as ao

    work = Path(tempfile.mkdtemp(prefix="compose-camera-"))
    ao.MASKS = work / "masks"
    path = work / "preview.png"
    preview_img.save(path)
    mask = ao.person_mask(path, "preview")
    return ao.bbox_from_mask(mask, ao.MASK_ALPHA_MIN), ao


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("preview")
    parser.add_argument("outline")
    parser.add_argument("out")
    parser.add_argument("--chrome", default=str(DEFAULT_CHROME))
    parser.add_argument("--offset", default="18,10", help="DX,DY nudge in screen px (near-match look)")
    parser.add_argument("--shrink", type=float, default=0.97)
    args = parser.parse_args()

    chrome_img = Image.open(args.chrome).convert("RGB")
    preview = fit_preview(Image.open(args.preview).convert("RGB"), chrome_img.size)
    outline = Image.open(args.outline)
    person_box, ao = segment_person(preview)
    ink_box = ao.bbox_from_mask(ao.ink_mask(outline.convert("RGBA")), ao.INK_ALPHA_MIN)
    offset = tuple(float(v) for v in args.offset.split(","))
    slide, info = compose(chrome_img, preview, outline, person_box, ink_box, offset, args.shrink)
    slide.save(args.out)
    print(args.out, slide.size, "frame", info["frame"], "scale", round(info["sx"], 4), "person", person_box)


if __name__ == "__main__":
    main()
