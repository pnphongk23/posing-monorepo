import json
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import tiktok_ingest as ti  # noqa: E402
import x_media as xm  # noqa: E402

YT = "https://www.youtube.com/watch?v=abc123XYZ"
X_VIDEO = "https://x.com/alexcooldev/status/1865283719952765122"
TIKTOK = "https://www.tiktok.com/@tezza/video/7710383474451959070"


def row(url="https://x.com/alex/status/1", **extra):
    return {"kind": "post", "url": url, "links": [], "has_video": False, **extra}


# ── which links count as videos ─────────────────────────────────────────────────────

@pytest.mark.parametrize("raw, expect", [
    ("https://youtu.be/abc123XYZ?t=10", ("youtube", YT)),
    ("https://www.youtube.com/watch?v=abc123XYZ&list=PL1", ("youtube", YT)),
    ("https://m.youtube.com/watch?v=abc123XYZ", ("youtube", YT)),
    ("https://www.youtube.com/shorts/abc123XYZ", ("youtube", YT)),
    ("https://www.tiktok.com/@tezza/video/7710383474451959070?lang=en", ("tiktok", TIKTOK)),
    ("https://twitter.com/alexcooldev/status/1865283719952765122/video/1", ("x", X_VIDEO)),
    ("https://x.com/alexcooldev/status/1865283719952765122.", ("x", X_VIDEO)),
])
def test_video_links_are_recognised_and_made_canonical(raw, expect):
    assert xm.classify_video_url(raw) == expect


@pytest.mark.parametrize("raw", [
    "https://blog.example.com/aso-notes",
    "https://www.youtube.com/@somechannel",
    "https://www.youtube.com/playlist?list=PL1",
    "https://www.tiktok.com/@tezza",
    "https://www.tiktok.com/@tezza/photo/7710383474451959070",
    "https://x.com/alexcooldev",
    "https://x.com/alexcooldev/status/notanumber",
    "https://t.co/AAA111",
    "not a url",
])
def test_links_that_are_not_one_video_are_dropped(raw):
    assert xm.classify_video_url(raw) is None


# ── collecting ──────────────────────────────────────────────────────────────────────

def test_a_post_with_a_video_contributes_its_own_url():
    found, skipped = xm.collect([row("https://x.com/alex/status/9", has_video=True)], [])
    assert found == [{"source_post": "https://x.com/alex/status/9", "platform": "x", "video_url": "https://x.com/alex/status/9"}]
    assert skipped == 0


def test_a_quote_whose_video_is_the_quoted_one_contributes_the_quoted_url_not_the_quoting_post():
    quoting = row("https://x.com/alex/status/10", has_video=False,
                  quoted={"url": "https://x.com/bob/status/4242", "has_video": True, "links": []})
    found, _ = xm.collect([quoting], [])
    assert [f["video_url"] for f in found] == ["https://x.com/bob/status/4242"]
    assert found[0]["source_post"] == "https://x.com/alex/status/10"


def test_video_links_in_posts_reposts_quotes_and_the_inbox_are_gathered_and_the_rest_ignored():
    rows = [
        row("https://x.com/alex/status/1", links=[YT, "https://blog.example.com/aso-notes"]),
        row("https://x.com/bob/status/2", kind="repost", reposted_by="Alex", links=[TIKTOK]),
        row("https://x.com/alex/status/3", quoted={"url": "https://x.com/c/status/4", "links": ["https://youtu.be/quoteVid01"], "has_video": False}),
    ]
    inbox = [("inbox", X_VIDEO), ("inbox", "https://www.tiktok.com/@tezza/photo/7710383474451959070")]
    found, _ = xm.collect(rows, inbox)
    assert [(f["platform"], f["source_post"]) for f in found] == [
        ("youtube", "https://x.com/alex/status/1"), ("tiktok", "https://x.com/bob/status/2"),
        ("youtube", "https://x.com/alex/status/3"), ("x", "inbox"),
    ]


def test_the_same_video_in_different_spellings_is_collected_once():
    rows = [row("https://x.com/a/status/1", links=["https://youtu.be/abc123XYZ"]),
            row("https://x.com/a/status/2", links=[YT + "&t=5"]),
            row("https://x.com/a/status/3", has_video=True)]
    found, _ = xm.collect(rows, [("inbox", "https://www.youtube.com/shorts/abc123XYZ"), ("inbox", "https://x.com/a/status/3")])
    assert [f["video_url"] for f in found] == [YT, "https://x.com/a/status/3"]
    assert found[0]["source_post"] == "https://x.com/a/status/1", "first sighting wins"


def test_at_most_fifteen_videos_a_week_and_the_overflow_is_counted():
    rows = [row(f"https://x.com/a/status/{i}", links=[f"https://youtu.be/vid{i:08d}"]) for i in range(20)]
    found, skipped = xm.collect(rows, [])
    assert len(found) == 15 and skipped == 5
    assert found[0]["video_url"].endswith("vid00000000") and found[-1]["video_url"].endswith("vid00000014")


def test_rows_without_the_video_fields_are_harmless():
    assert xm.collect([{"kind": "post", "url": "https://x.com/a/status/1", "text": "old row"}], []) == ([], 0)


def test_inbox_file_links_are_read_and_a_missing_inbox_is_fine(tmp_path):
    note = tmp_path / "x-2026-48.md"
    note.write_text(f"Alex recommended this: {YT}, and (see {X_VIDEO}).\nnot a link: foo.example\n", encoding="utf-8")
    assert [u for _, u in xm.inbox_urls(note)] == [YT, X_VIDEO]
    assert xm.inbox_urls(tmp_path / "missing.md") == []


# ── subtitles ───────────────────────────────────────────────────────────────────────

VTT = """WEBVTT
Kind: captions
Language: en

00:00:00.000 --> 00:00:02.000 align:start position:0%
all right so<00:00:01.000><c> here we are</c>

00:00:02.000 --> 00:00:03.000 align:start position:0%
all right so here we are

00:00:03.000 --> 00:00:05.000
in front of the elephants
"""


def test_vtt_becomes_plain_text_without_rolling_repeats_or_timing_tags():
    assert xm.vtt_to_text(VTT) == "all right so here we are in front of the elephants"


# ── one video, a whole run ──────────────────────────────────────────────────────────

class FakeYtDlp:
    """Answers yt-dlp calls: -J gives metadata, --write-subs writes a vtt, everything else is an audio download."""

    def __init__(self, infos, subs=None, fail=()):
        self.infos, self.subs, self.fail, self.calls = infos, subs or {}, set(fail), []

    def __call__(self, args):
        self.calls.append(args)
        url = args[-1]
        if url in self.fail:
            raise ti.YtDlpError(f"ERROR: [x] {url}: Video unavailable")
        if "-J" in args:
            return json.dumps(self.infos[url])
        out = Path(args[args.index("-o") + 1])
        if "--write-subs" in args:
            if url in self.subs:
                (out.parent / out.name.replace("%(ext)s", "en.vtt")).write_text(self.subs[url], encoding="utf-8")
            return ""
        (out.parent / out.name.replace("%(ext)s", "m4a")).write_text("audio", encoding="utf-8")
        return ""


def candidate(url, platform, source="https://x.com/a/status/1"):
    return {"source_post": source, "platform": platform, "video_url": url}


def whisper_stub(calls):
    def transcribe(url, name, audio_dir, run, audio_format="audio"):
        calls.append((url, audio_format))
        audio_dir.mkdir(parents=True, exist_ok=True)
        run(["-f", audio_format, "-o", str(audio_dir / f"{name}.%(ext)s"), url])
        return f"whisper text for {name}"
    return transcribe


def test_youtube_uses_its_subtitles_and_never_runs_whisper(tmp_path):
    ytdlp = FakeYtDlp({YT: {"title": "Talk", "duration": 600, "language": "en"}}, subs={YT: VTT})
    calls = []
    out = xm.process_video(candidate(YT, "youtube"), ytdlp, tmp_path, whisper_stub(calls), xm.fetch_subtitles)
    assert out["transcript"].endswith("in front of the elephants") and out["error"] is None
    assert out["title"] == "Talk" and out["duration"] == 600 and out["source_post"] == "https://x.com/a/status/1"
    assert calls == []
    assert any("--write-auto-subs" in c and "en,en-orig" in c for c in ytdlp.calls)


def test_youtube_without_subtitles_falls_back_to_audio_and_whisper(tmp_path):
    ytdlp = FakeYtDlp({YT: {"title": "Talk", "duration": 600}})
    calls = []
    out = xm.process_video(candidate(YT, "youtube"), ytdlp, tmp_path, whisper_stub(calls), xm.fetch_subtitles)
    assert out["transcript"] == "whisper text for youtube-abc123XYZ"
    assert calls == [(YT, "bestaudio/best")]


@pytest.mark.parametrize("url, platform, fmt", [(X_VIDEO, "x", "bestaudio/best"), (TIKTOK, "tiktok", "audio")])
def test_x_and_tiktok_go_straight_to_audio_and_whisper(tmp_path, url, platform, fmt):
    ytdlp = FakeYtDlp({url: {"title": "t", "duration": 30}}, subs={url: VTT})
    calls = []
    out = xm.process_video(candidate(url, platform), ytdlp, tmp_path, whisper_stub(calls), xm.fetch_subtitles)
    assert out["transcript"].startswith("whisper text") and calls == [(url, fmt)]
    assert not any("--write-subs" in c for c in ytdlp.calls)


def test_a_video_over_twenty_minutes_only_gets_metadata(tmp_path):
    ytdlp = FakeYtDlp({YT: {"title": "Long talk", "duration": 21 * 60}}, subs={YT: VTT})
    calls = []
    out = xm.process_video(candidate(YT, "youtube"), ytdlp, tmp_path, whisper_stub(calls), xm.fetch_subtitles)
    assert out["title"] == "Long talk" and out["transcript"] is None and out["error"] is None
    assert "20" in out["note"]
    assert calls == [] and len(ytdlp.calls) == 1, "only the metadata call"


def test_exactly_twenty_minutes_is_still_transcribed(tmp_path):
    ytdlp = FakeYtDlp({YT: {"title": "t", "duration": 20 * 60}}, subs={YT: VTT})
    assert xm.process_video(candidate(YT, "youtube"), ytdlp, tmp_path, None, xm.fetch_subtitles)["transcript"]


def test_one_failing_video_is_an_error_row_and_the_others_still_run(tmp_path):
    bad = "https://www.youtube.com/watch?v=gone0000000"
    infos = {YT: {"title": "ok", "duration": 60}, TIKTOK: {"title": "tt", "duration": 30}}
    ytdlp = FakeYtDlp(infos, subs={YT: VTT}, fail={bad})
    out_file = tmp_path / "videos.jsonl"
    rows = xm.run_media([candidate(bad, "youtube"), candidate(YT, "youtube"), candidate(TIKTOK, "tiktok")], out_file, ytdlp,
                        tmp_path, whisper_stub([]), xm.fetch_subtitles)
    assert [bool(r["error"]) for r in rows] == [True, False, False]
    assert "Video unavailable" in rows[0]["error"] and rows[0]["transcript"] is None
    assert [json.loads(line)["video_url"] for line in out_file.read_text().splitlines()] == [bad, YT, TIKTOK]
    assert set(rows[1]) >= {"source_post", "video_url", "platform", "title", "duration", "transcript", "error"}


def test_whisper_crash_or_timeout_is_an_error_row_not_a_crash(tmp_path):
    def boom(*args, **kwargs):
        raise subprocess.TimeoutExpired("whisper", 1800)
    ytdlp = FakeYtDlp({TIKTOK: {"title": "t", "duration": 30}})
    out = xm.process_video(candidate(TIKTOK, "tiktok"), ytdlp, tmp_path, boom, xm.fetch_subtitles)
    assert out["error"] and "whisper" in out["error"] and out["title"] == "t"


def test_unparseable_metadata_is_an_error_row(tmp_path):
    out = xm.process_video(candidate(YT, "youtube"), lambda args: "<html>", tmp_path, None, None)
    assert out["error"]


# ── the real transcribe_url: fake whisper binary, real silent/audible files ────────

@pytest.mark.skipif(not shutil.which("ffmpeg") or not shutil.which("ffprobe"), reason="ffmpeg needed")
def test_a_video_without_an_audio_track_is_reported_instead_of_whisper_failing(tmp_path, monkeypatch):
    silent, loud = tmp_path / "silent.mp4", tmp_path / "loud.mp4"
    base = ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=64x64:d=1"]
    subprocess.run([*base, "-pix_fmt", "yuv420p", str(silent)], check=True)
    subprocess.run([*base, "-f", "lavfi", "-i", "sine=d=1", "-shortest", "-pix_fmt", "yuv420p", str(loud)], check=True)
    assert ti.has_audio(silent) is False
    assert ti.has_audio(loud) is True

    fake_whisper = tmp_path / "whisper"
    fake_whisper.write_text('#!/bin/sh\nstem=$(basename "$1"); stem="${stem%.*}"\nwhile [ $# -gt 0 ]; do [ "$1" = "--output_dir" ] && out="$2"; shift; done\necho "fake transcript" > "$out/$stem.txt"\n')
    fake_whisper.chmod(0o755)
    monkeypatch.setenv("WHISPER_BIN", str(fake_whisper))

    def download(source):
        def run(args):
            dest = Path(args[args.index("-o") + 1].replace("%(ext)s", "mp4"))
            shutil.copy(source, dest)
        return run

    with pytest.raises(RuntimeError, match="không có audio"):
        ti.transcribe_url(X_VIDEO, "x-1", tmp_path / "a1", download(silent), "bestaudio/best")
    assert ti.transcribe_url(X_VIDEO, "x-2", tmp_path / "a2", download(loud), "bestaudio/best") == "fake transcript"


# ── the command line ────────────────────────────────────────────────────────────────

NOW = datetime(2026, 11, 29, 10, 0, tzinfo=ti.VN)


@pytest.fixture
def raw(tmp_path, monkeypatch):
    monkeypatch.setattr(xm, "RAW_DIR", tmp_path / "raw")
    monkeypatch.setattr(xm, "INBOX_DIR", tmp_path / "inbox")
    (tmp_path / "raw" / "2026-48").mkdir(parents=True)
    (tmp_path / "inbox").mkdir()
    return tmp_path


def write_x(raw, rows):
    (raw / "raw" / "2026-48" / "x.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows), encoding="utf-8")


def run_main(argv, ytdlp, subtitles_fn=xm.fetch_subtitles):
    return xm.main(argv, run=ytdlp, now=NOW, sleep=lambda s: None, transcribe_fn=whisper_stub([]), subtitles_fn=subtitles_fn)


def test_cli_reads_x_jsonl_and_the_inbox_and_writes_videos_jsonl(raw, capsys):
    write_x(raw, [row("https://x.com/a/status/1", links=[YT], has_video=True)])
    (raw / "inbox" / "x-2026-48.md").write_text(f"{TIKTOK}\n{YT}\n", encoding="utf-8")
    infos = {YT: {"title": "y", "duration": 60}, "https://x.com/a/status/1": {"title": "x", "duration": 10}, TIKTOK: {"title": "t", "duration": 20}}
    assert run_main([], FakeYtDlp(infos, subs={YT: VTT})) == 0
    out = [json.loads(line) for line in (raw / "raw" / "2026-48" / "videos.jsonl").read_text().splitlines()]
    assert [(r["platform"], r["source_post"]) for r in out] == [("x", "https://x.com/a/status/1"), ("youtube", "https://x.com/a/status/1"), ("tiktok", "inbox")]
    assert "3 video, 3 có transcript, 0 lỗi" in capsys.readouterr().out


def test_cli_without_x_jsonl_or_inbox_does_nothing_and_says_so(raw, capsys):
    assert run_main([], FakeYtDlp({})) == 0
    assert "không có link video" in capsys.readouterr().err
    assert not (raw / "raw" / "2026-48" / "videos.jsonl").exists()


def test_cli_url_flag_is_a_one_video_dry_run_with_its_own_file(raw):
    infos = {X_VIDEO: {"title": "t", "duration": 32}}
    assert run_main(["--url", X_VIDEO], FakeYtDlp(infos)) == 0
    dry = raw / "raw" / "2026-48" / "videos-dryrun.jsonl"
    assert json.loads(dry.read_text())["source_post"] == "dry-run"
    assert not (raw / "raw" / "2026-48" / "videos.jsonl").exists()


def test_cli_url_flag_refuses_something_that_is_not_a_video_link(raw, capsys):
    assert run_main(["--url", "https://blog.example.com/post"], FakeYtDlp({})) == 2
    assert "không phải link video" in capsys.readouterr().err


def test_cli_exit_code_is_1_only_when_every_video_failed(raw, capsys):
    write_x(raw, [row("https://x.com/a/status/1", links=[YT, TIKTOK])])
    assert run_main([], FakeYtDlp({TIKTOK: {"title": "t", "duration": 20}}, fail={YT})) == 0
    assert run_main([], FakeYtDlp({}, fail={YT, TIKTOK})) == 1
    assert "LỖI" in capsys.readouterr().err


def test_cli_no_transcribe_only_gathers_metadata(raw):
    write_x(raw, [row("https://x.com/a/status/1", links=[YT])])
    ytdlp = FakeYtDlp({YT: {"title": "y", "duration": 60}}, subs={YT: VTT})
    assert run_main(["--no-transcribe"], ytdlp) == 0
    assert len(ytdlp.calls) == 1
