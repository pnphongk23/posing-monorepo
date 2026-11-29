# marketing/tools/social

Read-only research tooling for the weekly playbook. Plan: `plans/261129-social-tooling/`.
Sources live in `marketing/research/sources.yaml`; only `status: approved` entries run.

## Setup
```
cd marketing/tools/social
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt   # yt-dlp>=2026.11.23, pyyaml, pytest
npm install                                                           # playwright, yaml, jsdom (tests)
```
Transcription uses the local `whisper` CLI (`WHISPER_BIN` to override, `WHISPER_MODEL` defaults to `small`) and `ffmpeg`.

## TikTok (weekly)
```
.venv/bin/python tiktok_ingest.py                       # approved sources -> marketing/research/raw/<YYYY-WW>/tiktok.jsonl
.venv/bin/python tiktok_ingest.py --handle @x --no-transcribe   # one-channel dry run, any status, writes tiktok-dryrun.jsonl
```

## X (owner-driven, secondary account only)
```
npm run x:login   # opens Chrome on ~/.ai-pose/x-profile; the owner signs in by hand and closes the window
npm run x:read    # at most 20 posts/day (X_DAILY_LIMIT can only lower the default 15), 10 per run
```
Any login/captcha/rate-limit/lock page, or a profile that loads with zero posts, writes a STOP to `~/.ai-pose/x-state.json`,
saves a screenshot next to it and exits 2. No further run happens that Vietnam-time day. The code has no like/follow/repost/reply/post
actions and never types into a page (`tests/x-guards.test.mjs` enforces it).

Each saved row is a `post` or a `repost` (original author, text, time and `reposted_by`), both cost one read. Rows also carry `links` (real URLs, never `t.co`),
`has_video`, and for quotes `quoted: {url, author, text, links, has_video}`.

## Videos from X (weekly, logged out)
```
.venv/bin/python x_media.py                         # x.jsonl + inbox/x-<YYYY-WW>.md -> raw/<YYYY-WW>/videos.jsonl
.venv/bin/python x_media.py --url <video_url>       # one-video dry run -> videos-dryrun.jsonl
```
Gathers posts with a video plus YouTube / TikTok / X status links (also from quotes and the inbox), deduplicated, at most 15 a week; videos over 20 minutes keep metadata only.
YouTube subtitles first, otherwise audio + local whisper. A video that fails (or has no audio track) becomes an error row; the run goes on.

## Playbook
`marketing/playbook/PROMPT.md` + `TEMPLATE.md`, checked with `.venv/bin/python check_playbook.py marketing/playbook/<YYYY-WW>.md`.

## Tests
```
.venv/bin/python -m pytest tests          # ingest + playbook checker
npm test                                  # X reader (node:test, jsdom fixtures)
```
