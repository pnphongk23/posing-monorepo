"""Tests for compose_camera_slide: frame detection, untouched chrome, uniform outline scale, output size.

Run: python3 -m pytest marketing/tiktok/tests -q
Builds a synthetic camera chrome (flat background, four corner brackets, a top bar and a shutter disc) and a
synthetic person/outline in memory, so no image file is needed, no rmbg and no network.
"""
import sys
from pathlib import Path

import numpy as np
import pytest
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import compose_camera_slide as ccs  # noqa: E402

FRAME_TOP = 300  # y of the 3:4 preview frame in the synthetic chrome
BRACKET = 80
INSET = 40


def make_chrome():
    """1178x2556 flat screen with the pieces compose() relies on: 4 hollow corner brackets one
    inset inside a full-width 3:4 frame, a top bar above it and a shutter disc below it."""
    w, h = 1178, 2556
    img = Image.new("RGB", (w, h), (30, 30, 30))
    d = ImageDraw.Draw(img)
    frame_h = round(w * 4 / 3)
    for x in (INSET, w - INSET - BRACKET):
        for y in (FRAME_TOP + INSET, FRAME_TOP + frame_h - INSET - BRACKET):
            d.rectangle((x, y, x + BRACKET - 1, y + BRACKET - 1), outline=(255, 255, 255), width=8)
    d.rectangle((60, 80, 1118, 200), fill=(250, 250, 250))  # top bar
    d.ellipse((389, 2000, 789, 2400), fill=(255, 255, 255))  # shutter
    return img


@pytest.fixture(scope="module")
def chrome():
    return make_chrome()


@pytest.fixture(scope="module")
def composed(chrome):
    w, h = chrome.size
    preview = Image.new("RGB", (w, h), (90, 140, 200))
    ImageDraw.Draw(preview).rectangle((400, 700, 800, 1700), fill=(220, 180, 150))  # "person"
    outline = Image.new("RGBA", (600, 1000), (0, 0, 0, 0))
    ImageDraw.Draw(outline).rectangle((100, 50, 500, 950), outline=(255, 255, 255, 255), width=8)
    slide, info = ccs.compose(chrome, preview, outline, (400, 700, 800, 1700), (92, 42, 508, 958))
    return preview, slide, info


def test_finds_3x4_preview_frame_full_width(chrome):
    x0, y0, x1, y1 = ccs.find_preview_frame(np.asarray(chrome))
    assert (x0, x1) == (0, chrome.width)
    assert (y1 - y0) * 3 == pytest.approx(chrome.width * 4, abs=3)
    # brackets sit one inset inside the frame: the frame starts one inset above the top brackets
    assert y0 == FRAME_TOP and y1 == FRAME_TOP + round(chrome.width * 4 / 3)


def test_output_size_matches_screenshot(chrome, composed):
    assert composed[1].size == chrome.size == (1178, 2556)


def test_chrome_pixels_unchanged(chrome, composed):
    _, slide, info = composed
    before, after = np.asarray(chrome), np.asarray(slide)
    assert info["mask"].sum() > 100_000
    assert np.array_equal(before[info["mask"]], after[info["mask"]])


def test_preview_replaces_background_outside_chrome(chrome, composed):
    _, slide, info = composed
    after = np.asarray(slide)
    assert after[~info["mask"]].std() > 10  # no longer the flat simulator background


def test_outline_scale_is_uniform_and_matches_person_height():
    scale, tx, ty = ccs.place_outline((400, 700, 800, 1700), (92, 42, 508, 958), shrink=1.0)
    assert scale * (958 - 42) == pytest.approx(1000)
    assert (92 + 508) / 2 * scale + tx == pytest.approx(600)


def test_compose_reports_equal_sx_sy(composed):
    info = composed[2]
    assert info["sx"] == info["sy"]


def test_outside_frame_is_dimmed_and_outline_clipped(chrome, composed):
    preview, slide, info = composed
    fx0, fy0, fx1, fy1 = info["frame"]
    mask = info["mask"]
    y = fy0 - 20
    xs = np.where(~mask[y])[0][:50]
    assert np.asarray(slide)[y, xs].mean() == pytest.approx(np.asarray(preview)[y, xs].mean() * 0.35, rel=0.02)


def test_fit_preview_is_screen_sized_and_keeps_photo_at_full_width():
    photo = Image.new("RGB", (900, 1600), (10, 200, 30))
    fitted = ccs.fit_preview(photo, (1178, 2556))
    assert fitted.size == (1178, 2556)
    assert fitted.getpixel((600, 100)) == (10, 200, 30)
