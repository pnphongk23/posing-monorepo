#!/usr/bin/env python3
"""Weekly videos from X: x.jsonl + inbox links -> raw/<YYYY-WW>/videos.jsonl (transcripts).

Read-only and logged out. Collects the videos an X source posted or recommended (posts with a video,
YouTube / TikTok / X status links in posts, quotes and the hand-pasted inbox/x-<YYYY-WW>.md), at most 15
a week. YouTube uses the published subtitles first; everything else (and YouTube without subtitles) is
audio + local whisper. One failing video becomes an error row, never a stopped run.

    .venv/bin/python x_media.py                        # this ISO week (Vietnam time)
    .venv/bin/python x_media.py --url <video_url>      # dry run for one video -> videos-dryrun.jsonl
"""
import argparse
import json
import re
import sys
import time
from datetime import datetime
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import tiktok_ingest as ti

RAW_DIR = ti.RAW_DIR
INBOX_DIR = ti.REPO / "marketing" / "research" / "inbox"
MAX_VIDEOS = 15
MAX_SECONDS = 20 * 60
URL_IN_TEXT = re.compile(r"https?://[^\s<>()\[\]\"']+")
SUB_NOISE = re.compile(r"<[^>]+>")


# ── which links are videos ──────────────────────────────────────────────────────────

def classify_video_url(raw):
    """(platform, canonical url) for a link that points at one video, else None."""
    url = urlparse(raw.strip().rstrip(".,;!?"))
    host = (url.hostname or "").lower().removeprefix("www.").removeprefix("m.")
    parts = [p for p in url.path.split("/") if p]
    if host == "youtu.be" and parts:
        return "youtube", f"https://www.youtube.com/watch?v={parts[0]}"
    if host == "youtube.com":
        if parts[:1] == ["watch"] and parse_qs(url.query).get("v"):
            return "youtube", f"https://www.youtube.com/watch?v={parse_qs(url.query)['v'][0]}"
        if parts[:1] in (["shorts"], ["live"]) and len(parts) > 1:
            return "youtube", f"https://www.youtube.com/watch?v={parts[1]}"
    if host in ("x.com", "twitter.com") and len(parts) >= 3 and parts[1] == "status" and parts[2].isdigit():
        return "x", f"https://x.com/{parts[0]}/status/{parts[2]}"
    if host == "tiktok.com" and len(parts) >= 3 and parts[1] == "video" and parts[2].isdigit():
        return "tiktok", f"https://www.tiktok.com/{parts[0]}/video/{parts[2]}"
    return None


def candidates_from_row(row):
    """Video links one x.jsonl row leads to: its own video, the quoted post's video, and linked videos."""
    source = row.get("url")
    quoted = row.get("quoted") or {}
    urls = []
    if row.get("has_video") and source:
        urls.append(source)
    if quoted.get("has_video") and quoted.get("url"):
        urls.append(quoted["url"])
    urls += list(row.get("links") or []) + list(quoted.get("links") or [])
    return [(source, u) for u in urls]


def inbox_urls(path):
    path = Path(path)
    if not path.exists():
        return []
    return [("inbox", u.rstrip(".,;!?")) for u in URL_IN_TEXT.findall(path.read_text(encoding="utf-8"))]


def collect(rows, inbox_pairs):
    """Distinct video links in order of appearance, capped at MAX_VIDEOS. Non-video links are dropped."""
    seen, out = set(), []
    pairs = [pair for row in rows for pair in candidates_from_row(row)] + list(inbox_pairs)
    for source, raw in pairs:
        found = classify_video_url(raw) if isinstance(raw, str) else None
        if not found or found[1] in seen:
            continue
        seen.add(found[1])
        out.append({"source_post": source, "platform": found[0], "video_url": found[1]})
    return out[:MAX_VIDEOS], max(0, len(out) - MAX_VIDEOS)


def read_jsonl(path):
    path = Path(path)
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


# ── subtitles ───────────────────────────────────────────────────────────────────────

def vtt_to_text(vtt):
    """Cue text only. YouTube auto captions repeat each line while it scrolls, so repeats are dropped."""
    lines = []
    for line in vtt.splitlines():
        line = SUB_NOISE.sub("", line).strip()
        if not line or "-->" in line or line.startswith(("WEBVTT", "Kind:", "Language:", "NOTE")) or line.isdigit():
            continue
        if not lines or lines[-1] != line:
            lines.append(line)
    return " ".join(lines)


def fetch_subtitles(url, name, sub_dir, run, language):
    """Published or auto subtitles as text; None when the video has none."""
    sub_dir.mkdir(parents=True, exist_ok=True)
    run(["--skip-download", "--no-playlist", "--write-subs", "--write-auto-subs", "--sub-format", "vtt",
         "--sub-langs", f"{language},{language}-orig", "-o", str(sub_dir / f"{name}.%(ext)s"), url])
    files = sorted(sub_dir.glob(f"{name}.*.vtt"))
    text = vtt_to_text(files[0].read_text(encoding="utf-8")) if files else ""
    return text or None


# ── one video ───────────────────────────────────────────────────────────────────────

def video_name(candidate):
    return f"{candidate['platform']}-{re.sub(r'[^A-Za-z0-9_-]', '', candidate['video_url'].rsplit('/', 1)[-1].split('=')[-1])}"


def audio_format(platform):
    return "audio" if platform == "tiktok" else "bestaudio/best"


def process_video(candidate, run, work_dir, transcribe_fn, subtitles_fn):
    """One output row. Everything that can go wrong with a single video ends up in `error`."""
    row = {**candidate, "title": None, "duration": None, "description": None, "transcript": None, "error": None}
    try:
        info = json.loads(run(["-J", "--no-playlist", candidate["video_url"]]))
        row["title"] = info.get("title")
        row["duration"] = info.get("duration")
        row["description"] = info.get("description")
        if (row["duration"] or 0) > MAX_SECONDS:
            row["note"] = f"dài {round(row['duration'] / 60)} phút (>20), chỉ lấy metadata"
            return row
        name = video_name(candidate)
        if candidate["platform"] == "youtube" and subtitles_fn:
            row["transcript"] = subtitles_fn(candidate["video_url"], name, work_dir / "subs", run, info.get("language") or "en")
            if row["transcript"]:
                row["note"] = "subtitle của YouTube"
        if not row["transcript"] and transcribe_fn:
            row["transcript"] = transcribe_fn(candidate["video_url"], name, work_dir / "audio", run, audio_format(candidate["platform"]))
            row["note"] = "whisper"
    except Exception as e:  # noqa: BLE001 - a bad video must not end the run
        row["error"] = str(e) or type(e).__name__
    return row


def run_media(candidates, out, run, work_dir, transcribe_fn, subtitles_fn, pause=lambda: None):
    rows = []
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", encoding="utf-8") as fh:
        for candidate in candidates:
            row = process_video(candidate, run, work_dir, transcribe_fn, subtitles_fn)
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
            fh.flush()
            rows.append(row)
            pause()
    return rows


def main(argv=None, run=None, now=None, transcribe_fn=ti.transcribe_url, subtitles_fn=fetch_subtitles, sleep=time.sleep):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--url", help="một video, bỏ qua x.jsonl và inbox (dry-run, chỉ đọc)")
    parser.add_argument("--week", help="nhãn tuần YYYY-WW (mặc định: tuần ISO giờ VN hiện tại)")
    parser.add_argument("--no-transcribe", action="store_true", help="chỉ lấy metadata, không subtitle/whisper")
    parser.add_argument("--out", help="file jsonl (mặc định raw/<tuần>/videos.jsonl, dry-run: videos-dryrun.jsonl)")
    args = parser.parse_args(argv)

    now = now or datetime.now(ti.VN)
    week = args.week or ti.week_label(now)
    run = run or ti.run_ytdlp
    week_dir = RAW_DIR / week

    skipped = 0
    if args.url:
        found = classify_video_url(args.url)
        if not found:
            print(f"LỖI: không phải link video YouTube/TikTok/X: {args.url}", file=sys.stderr)
            return 2
        candidates = [{"source_post": "dry-run", "platform": found[0], "video_url": found[1]}]
    else:
        candidates, skipped = collect(read_jsonl(week_dir / "x.jsonl"), inbox_urls(INBOX_DIR / f"x-{week}.md"))
        if not candidates:
            print(f"Tuần {week}: không có link video nào trong x.jsonl hoặc inbox/x-{week}.md.", file=sys.stderr)
            return 0

    out = Path(args.out) if args.out else week_dir / ("videos-dryrun.jsonl" if args.url else "videos.jsonl")
    rows = run_media(candidates, out, run, week_dir,
                     None if args.no_transcribe else transcribe_fn, None if args.no_transcribe else subtitles_fn,
                     pause=lambda: sleep(ti.random.uniform(*ti.PAUSE_RANGE)))
    failed = [r for r in rows if r["error"]]
    with_text = sum(1 for r in rows if r["transcript"])
    print(f"Tuần {week}: {len(rows)} video, {with_text} có transcript, {len(failed)} lỗi, "
          f"{skipped} bị bỏ vì quá {MAX_VIDEOS} video/tuần -> {out}")
    for r in failed:
        print(f"  LỖI {r['video_url']}: {r['error']}", file=sys.stderr)
    return 0 if len(failed) < len(rows) else 1


if __name__ == "__main__":
    sys.exit(main())
