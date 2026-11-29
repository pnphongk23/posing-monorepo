#!/usr/bin/env python3
"""Weekly TikTok ingest: approved sources -> marketing/research/raw/<YYYY-WW>/tiktok.jsonl.

Read-only and logged out: yt-dlp lists each channel, opens only the posts from the last 7 days,
and (videos only) transcribes the audio with local whisper. A failing channel becomes an error
row, never a crashed run.

    .venv/bin/python tiktok_ingest.py                      # every status: approved TikTok source
    .venv/bin/python tiktok_ingest.py --handle @x --no-transcribe   # one-channel dry run, any status
"""
import argparse
import json
import os
import random
import shutil
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import yaml

VN = timezone(timedelta(hours=7))
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SOURCES_PATH = REPO / "marketing" / "research" / "sources.yaml"
RAW_DIR = REPO / "marketing" / "research" / "raw"

WINDOW_DAYS = 7
PLAYLIST_END = 15
PAUSE_RANGE = (2, 6)
VALID_STATUS = {"pending", "approved", "rejected"}
VALID_FOR = {"product", "marketing"}
FALLBACK_WHISPER = "/Library/Frameworks/Python.framework/Versions/3.12/bin/whisper"


class SourcesError(ValueError):
    """sources.yaml does not match the schema."""


class YtDlpError(RuntimeError):
    """yt-dlp exited non-zero; the message is its last ERROR line."""


# ── sources ─────────────────────────────────────────────────────────────────────────

def load_sources(path):
    path = Path(path)
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    except OSError as e:
        raise SourcesError(f"{path}: không đọc được file ({e.strerror})")
    except yaml.YAMLError as e:
        raise SourcesError(f"{path}: không phải YAML hợp lệ ({e})")
    if not isinstance(data, dict) or not isinstance(data.get("sources"), list):
        raise SourcesError(f"{path}: cần khóa 'sources' là một danh sách")
    sources = []
    for i, entry in enumerate(data["sources"]):
        where = f"{path}: sources[{i}]"
        if not isinstance(entry, dict):
            raise SourcesError(f"{where}: mỗi mục phải là một mapping")
        for key in ("platform", "handle", "status"):
            if not isinstance(entry.get(key), str) or not entry[key].strip():
                raise SourcesError(f"{where}: thiếu '{key}'")
        if entry["status"] not in VALID_STATUS:
            raise SourcesError(
                f"{where} ({entry['handle']}): status '{entry['status']}' không hợp lệ, "
                f"chỉ nhận {sorted(VALID_STATUS)}"
            )
        topics = entry.get("for", [])
        if not isinstance(topics, list) or not set(topics) <= VALID_FOR:
            raise SourcesError(
                f"{where} ({entry['handle']}): 'for' phải là danh sách con của {sorted(VALID_FOR)}"
            )
        sources.append(entry)
    return sources


def bare_handle(handle):
    return handle.strip().lstrip("@")


def select_channels(sources, only_handle=None):
    """Approved TikTok handles; --handle picks one channel regardless of status."""
    if only_handle:
        return [bare_handle(only_handle)]
    return [
        bare_handle(s["handle"])
        for s in sources
        if s["platform"] == "tiktok" and s["status"] == "approved"
    ]


# ── time window ─────────────────────────────────────────────────────────────────────

def week_label(moment):
    iso = moment.astimezone(VN).isocalendar()
    return f"{iso.year}-{iso.week:02d}"


def in_window(timestamp, now):
    return timestamp >= now.timestamp() - WINDOW_DAYS * 86400


def iso_vn(timestamp):
    return datetime.fromtimestamp(timestamp, VN).isoformat(timespec="seconds")


# ── posts ───────────────────────────────────────────────────────────────────────────

def classify(info):
    """photo = every format is audio-only (vcodec none); a video also carries an audio format."""
    formats = info.get("formats") or []
    if not formats:
        return "unknown"
    return "photo" if all(f.get("vcodec") == "none" for f in formats) else "video"


def cover_url(info):
    thumbs = info.get("thumbnails") or []
    for thumb in thumbs:
        if thumb.get("id") == "cover":
            return thumb.get("url")
    return thumbs[0].get("url") if thumbs else info.get("thumbnail")


def build_record(info, handle, week):
    kind = classify(info)
    return {
        "week": week,
        "channel": f"@{handle}",
        "url": public_url(handle, info["id"], kind),
        "kind": kind,
        "posted_at": iso_vn(info["timestamp"]),
        "caption": info.get("description") or info.get("title") or "",
        "views": info.get("view_count"),
        "likes": info.get("like_count"),
        "saves": info.get("save_count"),
        "comments": info.get("comment_count"),
        "reposts": info.get("repost_count"),
        "cover": cover_url(info),
        "slides": "unavailable" if kind == "photo" else None,
        "transcript": None,
    }


def channel_url(handle):
    return f"https://www.tiktok.com/@{handle}"


def public_url(handle, post_id, kind):
    """The link people open: carousels live under /photo/, yt-dlp only accepts /video/."""
    return f"https://www.tiktok.com/@{handle}/{'photo' if kind == 'photo' else 'video'}/{post_id}"


def post_url(handle, post_id):
    return f"https://www.tiktok.com/@{handle}/video/{post_id}"


# ── yt-dlp / whisper ────────────────────────────────────────────────────────────────

def last_error_line(stderr):
    lines = [ln.strip() for ln in stderr.splitlines() if ln.strip()]
    errors = [ln for ln in lines if ln.startswith("ERROR:")]
    return (errors or lines or ["yt-dlp lỗi không có thông báo"])[-1]


TRANSIENT = "Unexpected response from webpage request"
ATTEMPTS = 3


def run_ytdlp(args, timeout=180, sleep=time.sleep):
    """TikTok intermittently answers with an unexpected page (checked 2026-11-29: the same URL fails, then works),
    so that one error is retried; every other failure is final."""
    for attempt in range(1, ATTEMPTS + 1):
        proc = subprocess.run(
            [sys.executable, "-m", "yt_dlp", "--no-warnings", *args],
            capture_output=True, text=True, timeout=timeout,
        )
        if proc.returncode == 0:
            return proc.stdout
        if TRANSIENT not in proc.stderr or attempt == ATTEMPTS:
            raise YtDlpError(last_error_line(proc.stderr))
        sleep(random.uniform(3, 8))


def whisper_bin():
    return os.environ.get("WHISPER_BIN") or shutil.which("whisper") or FALLBACK_WHISPER


def has_audio(path):
    """False only when ffprobe says the file has no audio stream (some X videos are silent screen recordings)."""
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return True
    probe = subprocess.run([ffprobe, "-v", "error", "-select_streams", "a", "-show_entries", "stream=index",
                            "-of", "csv=p=0", str(path)], capture_output=True, text=True, timeout=60)
    return probe.returncode != 0 or bool(probe.stdout.strip())


def transcribe_url(url, name, audio_dir, run, audio_format="audio"):
    """Audio of one video -> local whisper -> text. `name` is the file stem under audio_dir."""
    audio_dir.mkdir(parents=True, exist_ok=True)
    run(["-f", audio_format, "--no-playlist", "-o", str(audio_dir / f"{name}.%(ext)s"), url])
    audio = next((p for p in audio_dir.glob(f"{name}.*") if p.suffix not in {".txt", ".vtt"}), None)
    if audio is None:
        raise RuntimeError("yt-dlp không tải được audio")
    if not has_audio(audio):
        raise RuntimeError("video không có audio, không có gì để phiên âm")
    proc = subprocess.run(
        [whisper_bin(), str(audio), "--model", os.environ.get("WHISPER_MODEL", "small"), "--output_format", "txt",
         "--output_dir", str(audio_dir), "--fp16", "False", "--verbose", "False"],
        capture_output=True, text=True, timeout=1800,
    )
    transcript = audio_dir / f"{name}.txt"
    if proc.returncode != 0 or not transcript.exists():
        raise RuntimeError(last_error_line(proc.stderr) if proc.stderr else "whisper không ra transcript")
    return transcript.read_text(encoding="utf-8").strip()


def transcribe(handle, post_id, audio_dir, run):
    # "-x" fails on TikTok pages with "Unexpected response from webpage request" (checked 2026-11-29);
    # the audio-only format that every post carries downloads fine and whisper reads it as is.
    return transcribe_url(post_url(handle, post_id), post_id, audio_dir, run)


# ── ingest ──────────────────────────────────────────────────────────────────────────

def ingest_channel(handle, now, week, run, pause, transcribe_fn=None):
    """Rows for one channel. A failed listing raises YtDlpError; a failed post becomes an error row."""
    listing = json.loads(run(["--flat-playlist", "--playlist-end", str(PLAYLIST_END),
                              "-J", channel_url(handle)]))
    rows = []
    for entry in listing.get("entries") or []:
        stamp = entry.get("timestamp")
        if stamp is not None and not in_window(stamp, now):
            continue
        url = post_url(handle, entry["id"])
        pause()
        try:
            info = json.loads(run(["-J", url]))
            if info.get("timestamp") is None or not in_window(info["timestamp"], now):
                continue
            row = build_record(info, handle, week)
            if row["kind"] == "video" and transcribe_fn:
                try:
                    row["transcript"] = transcribe_fn(handle, info["id"])
                except Exception as e:
                    row["transcript_error"] = str(e)
            rows.append(row)
        except (YtDlpError, json.JSONDecodeError) as e:
            rows.append({"week": week, "channel": f"@{handle}", "url": url, "error": str(e)})
    return rows


def run_ingest(channels, now, week, out, run, pause, transcribe_fn):
    ok, failed, all_rows = 0, [], []
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", encoding="utf-8") as fh:
        for handle in channels:
            try:
                rows = ingest_channel(handle, now, week, run, pause, transcribe_fn)
                ok += 1
            except (YtDlpError, json.JSONDecodeError, subprocess.TimeoutExpired) as e:
                rows = [{"week": week, "channel": f"@{handle}", "error": str(e)}]
                failed.append(handle)
            for row in rows:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")
            fh.flush()
            all_rows.extend(rows)
            pause()
    photos = sum(1 for r in all_rows if r.get("kind") == "photo")
    videos = sum(1 for r in all_rows if r.get("kind") == "video")
    post_errors = sum(1 for r in all_rows if "error" in r and r["channel"][1:] not in failed)
    return {"channels_ok": ok, "channels_failed": failed, "photo": photos, "video": videos,
            "post_errors": post_errors, "rows": all_rows}


def main(argv=None, run=None, now=None, sleep=time.sleep, uniform=random.uniform):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--handle", help="một kênh, bỏ qua status (dry-run, chỉ đọc)")
    parser.add_argument("--no-transcribe", action="store_true", help="không chạy whisper cho video")
    parser.add_argument("--week", help="nhãn tuần YYYY-WW (mặc định: tuần ISO giờ VN hiện tại)")
    parser.add_argument("--sources", default=str(SOURCES_PATH))
    parser.add_argument("--out", help="file jsonl (mặc định raw/<tuần>/tiktok.jsonl, dry-run: tiktok-dryrun.jsonl)")
    args = parser.parse_args(argv)

    now = now or datetime.now(VN)
    week = args.week or week_label(now)
    run = run or run_ytdlp
    try:
        sources = load_sources(args.sources)
    except SourcesError as e:
        print(f"LỖI sources: {e}", file=sys.stderr)
        return 2

    channels = select_channels(sources, args.handle)
    if not channels:
        print("Không có nguồn TikTok nào status: approved, không có gì để chạy.", file=sys.stderr)
        return 0

    week_dir = RAW_DIR / week
    out = Path(args.out) if args.out else week_dir / ("tiktok-dryrun.jsonl" if args.handle else "tiktok.jsonl")
    transcribe_fn = None
    if not args.no_transcribe:
        transcribe_fn = lambda handle, post_id: transcribe(handle, post_id, week_dir / "audio", run)
    pause = lambda: sleep(uniform(*PAUSE_RANGE))

    result = run_ingest(channels, now, week, out, run, pause, transcribe_fn)
    print(f"Tuần {week}: {result['channels_ok']}/{len(channels)} kênh OK, "
          f"{result['photo']} photo, {result['video']} video, {result['post_errors']} bài lỗi -> {out}")
    for handle in result["channels_failed"]:
        reason = next(r["error"] for r in result["rows"] if r["channel"] == f"@{handle}" and "error" in r)
        print(f"  KÊNH LỖI @{handle}: {reason}", file=sys.stderr)
    return 0 if result["channels_ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
