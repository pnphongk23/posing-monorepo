"""Tests for render_v2 (slide renderer) and check_unique (duplicate-text / hook checks).

Run: python3 -m pytest marketing/tiktok/v2/tests -q
Style under test is plans/261208-tiktok-content-v2/style.md: 1080x1920, white text, 9 px near-black stroke,
text block top at y=330, 90 px side margin, no dark band.
"""
import json
import sys
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import render_v2 as r  # noqa: E402
import check_unique as cu  # noqa: E402

LONG = "Facing the camera straight on makes you look wider than you really are today"


def grey_photo(path, value=128, size=(1400, 2000)):
    Image.new("RGB", size, (value, value, value)).save(path)
    return path


def render(tmp_path, text, value=128):
    src = grey_photo(tmp_path / "in.png", value)
    out = tmp_path / "out.png"
    r.render_slide(src, text, out, grade=False)
    return np.asarray(Image.open(out).convert("RGB")).astype(int)


def text_bbox(arr):
    mask = (arr.min(axis=2) >= 250)  # white fill only
    ys, xs = np.where(mask)
    return xs.min(), ys.min(), xs.max(), ys.max()


def test_output_is_1080x1920(tmp_path):
    arr = render(tmp_path, "Save these 6 poses")
    assert arr.shape == (1920, 1080, 3)


def test_text_starts_at_fixed_top_and_stays_in_safe_zone(tmp_path):
    x0, y0, x1, y1 = text_bbox(render(tmp_path, "Save these 6 poses before your next photoshoot"))
    assert 325 <= y0 <= 420          # block top is y=330 (glyph ascender may sit a little lower)
    assert y1 <= 1400                # safe zone from style.md
    assert x0 >= 90 and x1 <= 1080 - 90


def test_long_text_wraps_inside_margins(tmp_path):
    arr = render(tmp_path, LONG)
    x0, y0, x1, y1 = text_bbox(arr)
    assert x0 >= 90 and x1 <= 990
    assert y1 - y0 > 2 * r.SIZE      # wrapped onto several lines, not one overflowing line


def test_wrap_lines_never_exceed_text_width():
    lines = r.wrap_lines(LONG)
    assert len(lines) >= 3
    font = r.load_font()
    assert all(font.getlength(l) <= r.TEXT_W for l in lines)


def test_stroke_is_dark_and_wider_than_fill(tmp_path):
    arr = render(tmp_path, "Chin down a little")
    x0, y0, x1, y1 = text_bbox(arr)
    # mid-height of the first line: left of the first white pixel there must be a near-black stroke pixel
    row = arr[(y0 + y1) // 2]
    white_x = np.where(row.min(axis=1) >= 250)[0]
    first = white_x.min()
    assert row[first - 4].max() <= 40


def test_no_dark_band_on_bright_photo(tmp_path):
    arr = render(tmp_path, LONG, value=240)
    x0, y0, x1, y1 = text_bbox(arr)
    margin = 70                      # stroke + blur shadow
    dark_rows = np.where((arr.max(axis=2) < 200).any(axis=1))[0]
    assert dark_rows.size and dark_rows.min() >= y0 - margin and dark_rows.max() <= y1 + margin
    # outside the text block the photo is untouched
    assert (arr[: y0 - margin] == 240).all() and (arr[y1 + margin:] == 240).all()
    # and the columns beside the text are untouched too
    assert (arr[:, : max(0, x0 - margin)] == 240).all()


def test_grade_is_mild(tmp_path):
    src = grey_photo(tmp_path / "in.png", 128)
    graded = r.grade(Image.open(src).convert("RGB"))
    a, b = np.asarray(graded).astype(int), np.asarray(Image.open(src).convert("RGB")).astype(int)
    assert np.abs(a - b).max() <= 20


def test_text_top_override_moves_block_and_stays_in_safe_zone(tmp_path):
    src = grey_photo(tmp_path / "in.png")
    out = tmp_path / "out.png"
    r.render_slide(src, "Hands on hips, elbows out. Instant posture.", out, grade=False, text_top=1000)
    x0, y0, x1, y1 = text_bbox(np.asarray(Image.open(out).convert("RGB")).astype(int))
    assert 995 <= y0 <= 1090 and y1 <= 1400


def test_text_top_that_pushes_text_out_of_safe_zone_is_rejected(tmp_path):
    src = grey_photo(tmp_path / "in.png")
    with pytest.raises(ValueError):
        r.render_slide(src, LONG, tmp_path / "out.png", grade=False, text_top=1300)
    with pytest.raises(ValueError):
        r.render_slide(src, "Short", tmp_path / "out.png", grade=False, text_top=100)


def test_render_post_uses_per_slide_text_top(tmp_path):
    (tmp_path / "raw").mkdir()
    grey_photo(tmp_path / "raw" / "1.png")
    (tmp_path / "slides.json").write_text(json.dumps([{"image": "raw/1.png", "text": "Low text here", "text_top": 1000}]))
    r.render_post(tmp_path)
    arr = np.asarray(Image.open(tmp_path / "out" / "01.png").convert("RGB")).astype(int)
    assert text_bbox(arr)[1] >= 995


def test_render_post_without_text_top_keeps_default(tmp_path):
    (tmp_path / "raw").mkdir()
    grey_photo(tmp_path / "raw" / "1.png")
    (tmp_path / "slides.json").write_text(json.dumps([{"image": "raw/1.png", "text": "Default spot"}]))
    r.render_post(tmp_path)
    arr = np.asarray(Image.open(tmp_path / "out" / "01.png").convert("RGB")).astype(int)
    assert text_bbox(arr)[1] <= 420


def test_render_post_writes_numbered_slides(tmp_path):
    (tmp_path / "raw").mkdir()
    for i in (1, 2):
        grey_photo(tmp_path / "raw" / f"{i}.png")
    (tmp_path / "slides.json").write_text(json.dumps([
        {"image": "raw/1.png", "text": "First hook here"},
        {"image": "raw/2.png", "text": "Second tip there"}]))
    r.render_post(tmp_path)
    assert sorted(p.name for p in (tmp_path / "out").iterdir()) == ["01.png", "02.png"]
    assert Image.open(tmp_path / "out" / "02.png").size == (1080, 1920)


def test_slide_without_text_is_rejected(tmp_path):
    (tmp_path / "raw").mkdir()
    grey_photo(tmp_path / "raw" / "1.png")
    (tmp_path / "slides.json").write_text(json.dumps([{"image": "raw/1.png", "text": "  "}]))
    with pytest.raises(ValueError):
        r.render_post(tmp_path)


# ---- check_unique ----

def post(root, name, texts, avoid=None, text_top=330):
    d = root / name
    d.mkdir()
    avoid = [[0, 1500, 100, 1600]] if avoid is None else avoid   # a corner the text never reaches
    (d / "slides.json").write_text(json.dumps(
        [{"image": f"raw/{i}.png", "text": t, "text_top": text_top, "avoid": avoid} for i, t in enumerate(texts)]))


def test_unique_posts_pass(tmp_path):
    post(tmp_path, "v01", ["Stand taller with this trick", "Hand in pocket, thumb out"])
    post(tmp_path, "v02", ["Hide behind your hands", "Shoe mirror shot works"])
    assert cu.check(tmp_path) == []


def test_duplicate_text_across_posts_is_reported(tmp_path):
    post(tmp_path, "v01", ["Stand taller with this trick", "Hand in pocket, thumb out"])
    post(tmp_path, "v02", ["Hide behind your hands", "Hand in pocket thumb out!"])
    errs = cu.check(tmp_path)
    assert len(errs) == 1 and "v01" in errs[0] and "v02" in errs[0]


def test_duplicate_text_inside_a_post_is_reported(tmp_path):
    post(tmp_path, "v01", ["Same words here", "same words here"])
    assert len(cu.check(tmp_path)) == 1


def test_hook_of_twelve_words_or_more_is_reported(tmp_path):
    post(tmp_path, "v01", ["one two three four five six seven eight nine ten eleven twelve"])
    assert any("12" in e or "words" in e for e in cu.check(tmp_path))


def test_step_numbering_is_reported(tmp_path):
    post(tmp_path, "v01", ["Step 2: lean on the wall"])
    assert len(cu.check(tmp_path)) == 1


def test_empty_text_is_reported(tmp_path):
    post(tmp_path, "v01", [""])
    assert len(cu.check(tmp_path)) == 1


# ---- avoid boxes: text must not cover the face or the body part the tip talks about ----

def test_text_block_bbox_matches_rendered_text(tmp_path):
    x0, y0, x1, y1 = r.text_block("Hands on hips, elbows out. Instant posture.", 600)
    arr = render(tmp_path, "Hands on hips, elbows out. Instant posture.")  # default top, only for width
    bx0, _, bx1, _ = text_bbox(arr)
    assert abs(x0 - bx0) <= 25 and abs(x1 - bx1) <= 25      # block is centred and as wide as the longest line
    assert y0 <= 600 + 5 and y1 >= 600 + 2 * r.SIZE


def test_missing_avoid_is_reported(tmp_path):
    d = tmp_path / "v01"
    d.mkdir()
    (d / "slides.json").write_text(json.dumps([{"image": "raw/0.png", "text": "Fine words here", "text_top": 330}]))
    errs = cu.check(tmp_path)
    assert len(errs) == 1 and "avoid" in errs[0]


def test_empty_avoid_is_reported(tmp_path):
    post(tmp_path, "v01", ["Fine words here"], avoid=[])
    assert any("avoid" in e for e in cu.check(tmp_path))


def test_text_over_avoid_box_is_reported(tmp_path):
    post(tmp_path, "v01", ["Fine words here"], avoid=[[300, 340, 700, 600]], text_top=330)
    errs = cu.check(tmp_path)
    assert len(errs) == 1 and "covers" in errs[0]


def test_text_clear_of_avoid_box_passes(tmp_path):
    post(tmp_path, "v01", ["Fine words here"], avoid=[[300, 900, 700, 1300]], text_top=330)
    assert cu.check(tmp_path) == []


def test_text_top_outside_200_1450_is_reported(tmp_path):
    post(tmp_path, "v01", ["Fine words here"], text_top=1500)
    assert any("text_top" in e for e in cu.check(tmp_path))


# ---- TEXT-AUDIT.md: every slide's text was checked against the pose in its photo ----
V2 = Path(__file__).resolve().parents[1]
AUDITED = ["v01", "v02", "v04", "v05", "v06"]


def audit_rows():
    rows = {}
    for line in (V2 / "TEXT-AUDIT.md").read_text(encoding="utf-8").splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) >= 5 and "/" in cells[0] and cells[0][:1] == "v":
            rows[cells[0]] = cells
    return rows


def test_text_audit_has_one_row_per_slide_and_none_mismatched():
    rows = audit_rows()
    for v in AUDITED:
        slides = json.loads((V2 / v / "slides.json").read_text(encoding="utf-8"))
        for i, s in enumerate(slides, 1):
            key = f"{v}/{i:02d}"
            assert key in rows, f"TEXT-AUDIT.md has no row for {key}"
            cells = rows[key]
            assert cells[1] == s["text"], f"{key}: audited text differs from slides.json"
            assert cells[3] in ("khớp", "đã sửa"), f"{key}: status {cells[3]!r}"
            assert len(cells[2]) > 15, f"{key}: describe the real pose"
    assert len(rows) == 30
