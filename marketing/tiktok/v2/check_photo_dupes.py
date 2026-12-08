"""Perceptual-hash (dHash 16x16) duplicate check: every v2 photo against earlier batches and against the other v2 photos.

Compares v0*/raw/* with ../b*/raw, ../r0*/raw (recursive) and ../../../../ai-pose-appstore/marketing/appstore/assets (recursive).
Flags a pair when the Hamming distance is <= LIMIT of 256 bits. Usage: python3 marketing/tiktok/v2/check_photo_dupes.py
"""
import sys
from itertools import combinations
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
LIMIT = 24
EXT = {".jpg", ".jpeg", ".png", ".webp"}
OTHERS = [*HERE.parent.glob("b*/raw"), *HERE.parent.glob("r0*/raw"),
          HERE.parents[2].parent / "ai-pose-appstore/marketing/appstore/assets"]


def dhash(path):
    im = ImageOps.exif_transpose(Image.open(path)).convert("L").resize((17, 16), Image.LANCZOS)
    a = np.asarray(im, dtype=int)
    return (a[:, 1:] > a[:, :-1]).flatten()


def images(root):
    return [p for p in Path(root).rglob("*") if p.suffix.lower() in EXT and "rejected" not in p.parts]


def main():
    mine = [p for p in HERE.glob("v0*/raw/*") if p.suffix.lower() in EXT]
    mine_h = {p: dhash(p) for p in mine}
    other = [p for root in OTHERS if root.exists() for p in images(root)]
    print(f"v2 photos: {len(mine)}; earlier images compared: {len(other)}; dHash 256 bit, flag <= {LIMIT}")
    hits = []
    for o in other:
        try:
            h = dhash(o)
        except Exception:
            continue
        for p, hp in mine_h.items():
            d = int((h != hp).sum())
            if d <= LIMIT:
                hits.append((d, p, o))
    for p, q in combinations(mine, 2):
        d = int((mine_h[p] != mine_h[q]).sum())
        if d <= LIMIT:
            hits.append((d, p, q))
    for d, p, q in sorted(hits):
        print(f"DUPLICATE d={d}: {p.relative_to(HERE)}  ~  {q}")
    print(f"closest distance over all pairs flagged: {min([h[0] for h in hits], default=None)}; duplicates: {len(hits)}")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
