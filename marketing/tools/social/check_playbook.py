#!/usr/bin/env python3
"""Checks a weekly playbook: required sections, a source link on every Marketing/Product bullet,
and at most 5 lines under "Thử ngay tuần này".

    python check_playbook.py marketing/playbook/2026-48.md
"""
import re
import sys
from pathlib import Path

REQUIRED = ["tóm tắt", "marketing", "product", "thử ngay tuần này", "nguồn lỗi/thiếu"]
LINKED = ("marketing", "product")
TRY_NOW = "thử ngay tuần này"
TRY_NOW_MAX = 5

URL = re.compile(r"https?://[^\s)>\]]+")
BULLET = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s+")
COMMENT = re.compile(r"<!--.*?-->")


def section_key(title):
    title = title.strip().lower()
    return next((name for name in REQUIRED if title.startswith(name)), None)


def split_sections(lines):
    """[(key, [(line_number, text)])] for each `## ` section; unknown headings get key None."""
    sections, current = [], None
    for number, raw in enumerate(lines, 1):
        if raw.startswith("## "):
            current = (section_key(raw[3:]), raw[3:].strip(), [])
            sections.append(current)
        elif current is not None:
            current[2].append((number, COMMENT.sub("", raw).rstrip()))
    return sections


def bullets(body):
    """Group a section's lines into bullets; also return prose lines that are not part of any bullet."""
    groups, stray, previous_blank = [], [], True
    for number, text in body:
        if not text.strip():
            previous_blank = True
            continue
        if text.lstrip().startswith("#"):
            previous_blank = True
            continue
        if BULLET.match(text):
            groups.append((number, [text]))
        elif groups and (not previous_blank or text.startswith((" ", "\t"))):
            groups[-1][1].append(text)
        else:
            stray.append(number)
        previous_blank = False
    return groups, stray


def check(text):
    errors = []
    sections = split_sections(text.splitlines())
    present = {key for key, _, _ in sections if key}
    for name in REQUIRED:
        if name not in present:
            errors.append(f"thiếu mục '## {name}'")

    for key, title, body in sections:
        if key in LINKED:
            groups, stray = bullets(body)
            for number in stray:
                errors.append(f"dòng {number}: mục {title} chỉ nhận bullet, mỗi ý phải có link nguồn")
            for number, lines in groups:
                if not URL.search(" ".join(lines)):
                    errors.append(f"dòng {number}: ý không có link nguồn ({lines[0].strip()[:60]})")
        elif key == TRY_NOW:
            used = [n for n, t in body if t.strip() and not t.lstrip().startswith("#")]
            if len(used) > TRY_NOW_MAX:
                errors.append(f"mục '{title}' có {len(used)} dòng, tối đa {TRY_NOW_MAX}")
    return errors


def main(argv):
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    failed = False
    for name in argv:
        errors = check(Path(name).read_text(encoding="utf-8"))
        for error in errors:
            print(f"{name}: {error}", file=sys.stderr)
        print(f"{name}: {'FAIL' if errors else 'OK'}")
        failed = failed or bool(errors)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
