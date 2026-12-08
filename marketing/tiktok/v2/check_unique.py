"""Checks the v2 posts: duplicate slide text (inside a post and across posts), hooks of 12+ words, "step N", empty text,
text_top outside 200..1450, and text covering a slide's `avoid` boxes (face + the body part the tip talks about, [x0,y0,x1,y1] in 1080x1920 px).

Usage: python3 marketing/tiktok/v2/check_unique.py [v2 dir]   (default: this file's directory); exit 1 on any error.
"""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render_v2 import text_block

MAX_WORDS = 11
TOP_MIN, TOP_MAX = 200, 1450


def overlaps(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def norm(text):
    return " ".join(re.findall(r"[a-z0-9']+", text.lower()))


def check(root):
    seen, errors = {}, []
    for slides_file in sorted(Path(root).glob("v*/slides.json")):
        post = slides_file.parent.name
        for i, s in enumerate(json.loads(slides_file.read_text()), 1):
            where, text = f"{post} slide {i}", s.get("text", "")
            key = norm(text)
            if not key:
                errors.append(f"{where}: empty text")
                continue
            if len(text.split()) > MAX_WORDS:
                errors.append(f"{where}: {len(text.split())} words (limit {MAX_WORDS}): {text!r}")
            if re.search(r"\bstep\s*\d", text, re.I):
                errors.append(f"{where}: contains 'step N': {text!r}")
            top = s.get("text_top", 330)
            if not TOP_MIN <= top <= TOP_MAX:
                errors.append(f"{where}: text_top {top} outside {TOP_MIN}..{TOP_MAX}")
            avoid = s.get("avoid") or []
            if not avoid:
                errors.append(f"{where}: no `avoid` boxes (face + body part the tip talks about)")
            block = text_block(text, top)
            for box in avoid:
                if overlaps(block, box):
                    errors.append(f"{where}: text block {block} covers avoid box {box}")
            if key in seen:
                errors.append(f"duplicate text: {seen[key]} and {where}: {text!r}")
            else:
                seen[key] = where
    return errors


if __name__ == "__main__":
    errs = check(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent)
    print("\n".join(errs) if errs else "check_unique: 0 errors")
    sys.exit(1 if errs else 0)
