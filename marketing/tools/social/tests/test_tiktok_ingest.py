import json
import sys
from datetime import datetime, timedelta
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import tiktok_ingest as ti  # noqa: E402

FIXTURES = Path(__file__).parent / "fixtures"
VN = ti.VN


def fixture(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


PHOTO = fixture("post-photo.json")      # real yt-dlp -J of a @stronger_gymapp carousel
VIDEO = fixture("post-video.json")      # real yt-dlp -J of a @stauraapp video
CHANNEL = fixture("channel-flat.json")  # real flat listing of @stauraapp (6 posts)

# yt-dlp's real stderr for a channel TikTok refuses to list
BLOCKED_STDERR = "ERROR: [TikTok] foo: Unable to extract secondary user ID; please report this issue"


def no_pause():
    pass


# ── photo / video classification ────────────────────────────────────────────────────

def test_carousel_fixture_is_photo_although_it_has_an_audio_format():
    assert [f["vcodec"] for f in PHOTO["formats"]] == ["none"]
    assert ti.classify(PHOTO) == "photo"


def test_video_fixture_is_video_even_though_it_also_lists_an_audio_only_format():
    codecs = [f["vcodec"] for f in VIDEO["formats"]]
    assert "none" in codecs and len(set(codecs)) > 1
    assert ti.classify(VIDEO) == "video"


def test_post_without_formats_is_unknown_not_guessed():
    assert ti.classify({"id": "1", "formats": []}) == "unknown"


def test_photo_record_keeps_metrics_cover_and_marks_slides_unavailable():
    row = ti.build_record(PHOTO, "stronger_gymapp", "2026-48")
    assert row["kind"] == "photo"
    assert row["channel"] == "@stronger_gymapp"
    assert row["url"] == "https://www.tiktok.com/@stronger_gymapp/photo/7712079653128654102"
    assert row["caption"] == PHOTO["description"]
    assert (row["views"], row["likes"], row["saves"], row["comments"]) == (
        PHOTO["view_count"], PHOTO["like_count"], PHOTO["save_count"], PHOTO["comment_count"])
    assert row["cover"].startswith("https://")
    assert row["slides"] == "unavailable"
    assert row["transcript"] is None
    assert row["posted_at"] == datetime.fromtimestamp(PHOTO["timestamp"], VN).isoformat(timespec="seconds")
    assert row["posted_at"].endswith("+07:00")


# ── 7-day window and ISO week (Vietnam time) ────────────────────────────────────────

NOW = datetime(2026, 11, 30, 9, 0, 0, tzinfo=VN)  # Monday


def test_window_includes_exactly_seven_days_and_excludes_one_second_older():
    boundary = NOW.timestamp() - 7 * 86400
    assert ti.in_window(boundary, NOW)
    assert not ti.in_window(boundary - 1, NOW)
    assert ti.in_window(NOW.timestamp(), NOW)


def test_week_label_flips_at_monday_midnight_vietnam_time_not_utc():
    sunday_last_second = datetime(2026, 11, 29, 23, 59, 59, tzinfo=VN)
    monday_first_second = datetime(2026, 11, 30, 0, 0, 0, tzinfo=VN)
    assert ti.week_label(sunday_last_second) == "2026-48"
    assert ti.week_label(monday_first_second) == "2026-49"
    # 17:00 UTC Sunday is already Monday 00:00 in Vietnam
    utc_instant = datetime.fromisoformat("2026-11-29T17:00:00+00:00")
    assert ti.week_label(utc_instant) == "2026-49"


def test_week_label_uses_the_iso_year_around_new_year():
    assert ti.week_label(datetime(2026, 12, 31, 12, 0, tzinfo=VN)) == "2026-53"
    assert ti.week_label(datetime(2027, 1, 3, 12, 0, tzinfo=VN)) == "2026-53"
    assert ti.week_label(datetime(2027, 1, 4, 0, 0, tzinfo=VN)) == "2027-01"


def replaying_runner(listing, posts, calls=None):
    """Replays recorded yt-dlp output at the subprocess boundary."""
    def run(args):
        if calls is not None:
            calls.append(args)
        if "--flat-playlist" in args:
            return json.dumps(listing)
        url = args[-1]
        post_id = url.rsplit("/", 1)[-1]
        if post_id not in posts:
            raise ti.YtDlpError(f"ERROR: [TikTok] {post_id}: Video not available")
        return json.dumps(posts[post_id])
    return run


def video_post(post_id, stamp):
    return {**VIDEO, "id": post_id, "timestamp": stamp,
            "webpage_url": f"https://www.tiktok.com/@stauraapp/video/{post_id}"}


def test_only_posts_inside_the_window_are_opened_and_kept():
    # window start falls between the 4th (1795821172) and 5th (1795793368) post
    now = datetime.fromtimestamp(1795821172 + 7 * 86400, VN)
    posts = {e["id"]: video_post(e["id"], e["timestamp"]) for e in CHANNEL["entries"]}
    calls = []
    rows = ti.ingest_channel("stauraapp", now, "2026-48", replaying_runner(CHANNEL, posts, calls), no_pause)
    kept = [r["url"].rsplit("/", 1)[-1] for r in rows]
    assert kept == [e["id"] for e in CHANNEL["entries"][:4]]
    opened = [c[-1].rsplit("/", 1)[-1] for c in calls if "--flat-playlist" not in c]
    assert opened == kept, "posts older than the window must not be fetched at all"


def test_listing_without_timestamps_falls_back_to_the_post_timestamp():
    listing = {"entries": [{"id": "111"}, {"id": "222"}]}
    now = datetime.fromtimestamp(1795927122 + 3600, VN)
    posts = {"111": video_post("111", 1795927122), "222": video_post("222", 1795927122 - 30 * 86400)}
    rows = ti.ingest_channel("stauraapp", now, "2026-48", replaying_runner(listing, posts), no_pause)
    assert [r["url"].rsplit("/", 1)[-1] for r in rows] == ["111"]


def test_photo_and_video_rows_from_one_channel_are_classified_by_their_own_formats():
    listing = {"entries": [{"id": "photo1", "timestamp": PHOTO["timestamp"]},
                           {"id": "video1", "timestamp": VIDEO["timestamp"]}]}
    posts = {"photo1": PHOTO, "video1": VIDEO}
    now = datetime.fromtimestamp(VIDEO["timestamp"] + 3600, VN)
    rows = ti.ingest_channel("mixed", now, "2026-48", replaying_runner(listing, posts), no_pause)
    assert [r["kind"] for r in rows] == ["photo", "video"]


# ── transcription ───────────────────────────────────────────────────────────────────

def test_only_videos_are_transcribed_and_a_whisper_failure_keeps_the_row():
    listing = {"entries": [{"id": "photo1", "timestamp": PHOTO["timestamp"]},
                           {"id": "video1", "timestamp": VIDEO["timestamp"]}]}
    posts = {"photo1": PHOTO, "video1": VIDEO}
    now = datetime.fromtimestamp(VIDEO["timestamp"] + 3600, VN)
    asked = []

    def ok(handle, post_id):
        asked.append(post_id)
        return "hello there"

    rows = ti.ingest_channel("mixed", now, "2026-48", replaying_runner(listing, posts), no_pause, ok)
    assert asked == [VIDEO["id"]]
    assert rows[0]["transcript"] is None and rows[1]["transcript"] == "hello there"

    def broken(handle, post_id):
        raise RuntimeError("whisper không ra transcript")

    rows = ti.ingest_channel("mixed", now, "2026-48", replaying_runner(listing, posts), no_pause, broken)
    assert rows[1]["kind"] == "video" and rows[1]["transcript"] is None
    assert "whisper" in rows[1]["transcript_error"]


# ── failures stay local ─────────────────────────────────────────────────────────────

def test_a_blocked_channel_becomes_an_error_row_and_the_run_continues(tmp_path):
    good_listing = {"entries": [{"id": "photo1", "timestamp": PHOTO["timestamp"]}]}

    def run(args):
        url = args[-1]
        if "@blocked" in url:
            raise ti.YtDlpError(BLOCKED_STDERR)
        if "--flat-playlist" in args:
            return json.dumps(good_listing)
        return json.dumps(PHOTO)

    now = datetime.fromtimestamp(PHOTO["timestamp"] + 3600, VN)
    out = tmp_path / "tiktok.jsonl"
    result = ti.run_ingest(["blocked", "good"], now, "2026-48", out, run, no_pause, None)

    assert result["channels_ok"] == 1
    assert result["channels_failed"] == ["blocked"]
    assert result["photo"] == 1
    lines = [json.loads(ln) for ln in out.read_text(encoding="utf-8").splitlines()]
    assert lines[0]["channel"] == "@blocked"
    assert "Unable to extract secondary user ID" in lines[0]["error"]
    assert lines[1]["channel"] == "@good" and lines[1]["kind"] == "photo"


def test_one_unavailable_post_does_not_fail_its_channel():
    listing = {"entries": [{"id": "gone", "timestamp": VIDEO["timestamp"]},
                           {"id": "video1", "timestamp": VIDEO["timestamp"]}]}
    now = datetime.fromtimestamp(VIDEO["timestamp"] + 3600, VN)
    rows = ti.ingest_channel("c", now, "2026-48", replaying_runner(listing, {"video1": VIDEO}), no_pause)
    assert "Video not available" in rows[0]["error"] and rows[0]["url"].endswith("/gone")
    assert rows[1]["kind"] == "video"


def test_last_error_line_prefers_the_final_error_over_warnings():
    stderr = "WARNING: impersonation\nERROR: first\nsome noise\nERROR: [TikTok] x: the real reason\n"
    assert ti.last_error_line(stderr) == "ERROR: [TikTok] x: the real reason"
    assert ti.last_error_line("") == "yt-dlp lỗi không có thông báo"


# ── sources.yaml: status gate and schema ────────────────────────────────────────────

def write_sources(tmp_path, text):
    path = tmp_path / "sources.yaml"
    path.write_text(text, encoding="utf-8")
    return path


SOURCES = """
sources:
  - {platform: tiktok, handle: "@ok_one", status: approved, for: [marketing], why: a}
  - {platform: tiktok, handle: "@waiting", status: pending, for: [marketing], why: b}
  - {platform: tiktok, handle: "@dropped", status: rejected}
  - {platform: x, handle: "@xhandle", status: approved, for: [product], why: c}
  - {platform: linkedin, handle: Someone, status: approved}
"""


def test_pending_rejected_and_non_tiktok_sources_are_skipped(tmp_path):
    sources = ti.load_sources(write_sources(tmp_path, SOURCES))
    assert ti.select_channels(sources) == ["ok_one"]


def test_handle_flag_runs_one_channel_whatever_its_status(tmp_path):
    sources = ti.load_sources(write_sources(tmp_path, SOURCES))
    assert ti.select_channels(sources, "@waiting") == ["waiting"]


def test_the_shipped_sources_file_is_valid_and_only_the_approved_tiktok_channels_run():
    sources = ti.load_sources(ti.SOURCES_PATH)
    by_status = {}
    for s in sources:
        by_status.setdefault(s["status"], []).append(s)
    assert {s["handle"] for s in by_status["approved"] if s["platform"] == "x"} == {"@alexcooldev"}
    channels = ti.select_channels(sources)
    assert len(channels) == 12 and "stronger_gymapp" in channels
    assert not {"hevyapp", "canva", "notion", "chatgpt"} & set(channels), "the new off-niche channels wait for the owner"
    assert all(s["status"] == "pending" for s in sources if s["platform"] == "linkedin")
    assert all(s.get("example") for s in sources if s["platform"] == "tiktok")


@pytest.mark.parametrize("text, expect", [
    ("hello: world", "'sources'"),
    ("sources: nope", "'sources'"),
    ("sources:\n  - just a string", "mapping"),
    ("sources:\n  - {platform: tiktok, status: approved}", "thiếu 'handle'"),
    ("sources:\n  - {platform: tiktok, handle: '@a'}", "thiếu 'status'"),
    ("sources:\n  - {platform: tiktok, handle: '@a', status: maybe}", "status 'maybe'"),
    ("sources:\n  - {platform: tiktok, handle: '@a', status: approved, for: [sales]}", "'for'"),
    ("sources: [unclosed", "YAML"),
])
def test_a_malformed_sources_file_is_reported_with_the_reason(tmp_path, text, expect):
    with pytest.raises(ti.SourcesError) as err:
        ti.load_sources(write_sources(tmp_path, text))
    assert expect in str(err.value)


def test_missing_sources_file_is_a_sources_error(tmp_path):
    with pytest.raises(ti.SourcesError):
        ti.load_sources(tmp_path / "nope.yaml")


# ── CLI ─────────────────────────────────────────────────────────────────────────────

def test_cli_with_a_bad_sources_file_exits_2_and_names_the_problem(tmp_path, capsys):
    path = write_sources(tmp_path, "sources:\n  - {platform: tiktok, status: approved}")
    assert ti.main(["--sources", str(path)]) == 2
    assert "thiếu 'handle'" in capsys.readouterr().err


def test_cli_without_approved_sources_does_not_touch_the_network(tmp_path, capsys):
    path = write_sources(tmp_path, "sources:\n  - {platform: tiktok, handle: '@w', status: pending}")

    def forbidden(args):
        raise AssertionError("must not call yt-dlp")

    assert ti.main(["--sources", str(path)], run=forbidden) == 0
    assert "approved" in capsys.readouterr().err


def test_cli_dry_run_writes_a_separate_file_and_honours_no_transcribe(tmp_path, capsys):
    path = write_sources(tmp_path, "sources:\n  - {platform: tiktok, handle: '@w', status: pending}")
    listing = {"entries": [{"id": "photo1", "timestamp": PHOTO["timestamp"]},
                           {"id": "video1", "timestamp": VIDEO["timestamp"]}]}
    calls = []
    run = replaying_runner(listing, {"photo1": PHOTO, "video1": VIDEO}, calls)
    out = tmp_path / "dry.jsonl"
    now = datetime.fromtimestamp(VIDEO["timestamp"] + 3600, VN)
    slept = []
    code = ti.main(["--handle", "@w", "--no-transcribe", "--out", str(out)],
                   run=run, now=now, sleep=slept.append, uniform=lambda a, b: a)
    assert code == 0
    assert not any("-x" in c for c in calls), "no audio download without transcription"
    rows = [json.loads(ln) for ln in out.read_text(encoding="utf-8").splitlines()]
    assert [r["kind"] for r in rows] == ["photo", "video"]
    assert all(r["transcript"] is None for r in rows)
    assert "1 photo, 1 video" in capsys.readouterr().out
    assert slept and all(s == ti.PAUSE_RANGE[0] for s in slept)


def test_cli_exits_1_when_every_channel_failed(tmp_path, capsys):
    path = write_sources(tmp_path, "sources:\n  - {platform: tiktok, handle: '@w', status: approved}")

    def run(args):
        raise ti.YtDlpError(BLOCKED_STDERR)

    out = tmp_path / "t.jsonl"
    code = ti.main(["--sources", str(path), "--out", str(out), "--no-transcribe"],
                   run=run, now=NOW, sleep=lambda s: None)
    assert code == 1
    assert "KÊNH LỖI @w" in capsys.readouterr().err


# ── yt-dlp retry on TikTok's intermittent bad page ──────────────────────────────────

class FakeProc:
    def __init__(self, code, out="", err=""):
        self.returncode, self.stdout, self.stderr = code, out, err


def scripted_subprocess(monkeypatch, results):
    calls = []

    def fake(cmd, **kwargs):
        calls.append(cmd)
        return results[len(calls) - 1]

    monkeypatch.setattr(ti.subprocess, "run", fake)
    return calls


def test_the_intermittent_bad_page_is_retried_until_it_works(monkeypatch):
    bad = FakeProc(1, err=f"ERROR: [TikTok] 1: {ti.TRANSIENT}; please report")
    calls = scripted_subprocess(monkeypatch, [bad, bad, FakeProc(0, out="{}")])
    naps = []
    assert ti.run_ytdlp(["-J", "u"], sleep=naps.append) == "{}"
    assert len(calls) == 3 and len(naps) == 2 and all(3 <= n <= 8 for n in naps)


def test_the_bad_page_gives_up_after_three_attempts_with_its_reason(monkeypatch):
    bad = FakeProc(1, err=f"ERROR: [TikTok] 1: {ti.TRANSIENT}; please report")
    calls = scripted_subprocess(monkeypatch, [bad] * 5)
    with pytest.raises(ti.YtDlpError, match="Unexpected response"):
        ti.run_ytdlp(["-J", "u"], sleep=lambda s: None)
    assert len(calls) == ti.ATTEMPTS


def test_any_other_failure_is_not_retried(monkeypatch):
    calls = scripted_subprocess(monkeypatch, [FakeProc(1, err=BLOCKED_STDERR), FakeProc(0, out="{}")])
    with pytest.raises(ti.YtDlpError, match="secondary user ID"):
        ti.run_ytdlp(["-J", "u"], sleep=lambda s: None)
    assert len(calls) == 1
