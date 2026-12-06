#!/usr/bin/env bash
# Usage: [SHOTS_DIR=<dir>] run.sh <simulator-udid> [flow-file ...]   (default: every flow in flows/)
# Flow files may be given relative to this directory or repo-relative (`$MAESTRO_FLOWS` of scripts/affected-tests.sh).
# With SHOTS_DIR set, flows run one by one and the final screen of each is saved as <flow>.png.
# Flows tagged `e2e` sign in with the real QA account and need the gitignored credentials; without
# E2E_EMAIL in the environment they are excluded, so the default run stays green with no credentials
# (with SHOTS_DIR set the per-flow loop skips those files outright):
#   set -a; . ./e2e.local.env; set +a; ./run.sh <udid>
set -euo pipefail
cd "$(dirname "$0")"
udid=${1:?simulator udid}; shift || true
# Flow paths from scripts/affected-tests.sh are repo-relative; this script runs from its own directory.
flow_args=(); for a in "$@"; do flow_args+=("${a#mobile/iosApp/maestro/}"); done
set -- ${flow_args[@]+"${flow_args[@]}"}
# Disk gate: the lane-2 simulator accumulates XCTest attachments fast enough to fill the volume (it
# happened on 1.1 build 17), and an ENOSPC mid-run reads as random test failures. Refuse to start
# below the floor instead of discovering it halfway through a suite.
min_free_gb=${RUN_MIN_FREE_GB:-3}
free_gb=$(df -g / | awk 'NR==2 {print $4}')
if [ "${free_gb:-0}" -lt "$min_free_gb" ]; then
  echo "run.sh: refusing to start - ${free_gb:-0} GB free on /, need ${min_free_gb} GB. Attachments live under" \
       "~/Library/Developer/CoreSimulator/Devices/<udid>/data/Containers/Data/InternalDaemon/*/Attachments."
  exit 3
fi
# Disk hygiene, lane 2 only (never another simulator, never erase). Two sizes matter: XCTest
# attachments inside the device, and the per-run xctestrunner build in $TMPDIR. Shared DerivedData
# (/tmp/dd-*) is deliberately NOT deleted here — it belongs to builds other workers are using, and a
# test run must not pull it out from under them.
purge_attachments() {
  case "$udid" in CF871F97*) ;; *) return 0 ;; esac
  find "$HOME/Library/Developer/CoreSimulator/Devices/$udid/data/Containers/Data/InternalDaemon/"*/Attachments \
    -type f -mmin +10 -delete 2>/dev/null || true
  find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'maestro_xctestrunner_*' -mmin +10 -exec rm -rf {} + 2>/dev/null || true
}
purge_attachments
./check-traceability.sh
export MAESTRO_CLI_NO_ANALYTICS=1
# Tags that keep a flow out of a run (a flow that fails fast on a missing precondition must never redden the suite):
#  - `e2e` flows sign in with the real QA account, so they run only when E2E_EMAIL exists;
#  - `stale` flows describe behaviour that moved (their header says what) and never run until rewritten;
#  - `manual-ax` flows need the simulator set to dark mode and an accessibility text size by hand (see their
#    headers), which this script never applies. They run only with RUN_MANUAL_AX=1, and only after the simulator
#    is read back as dark and the exact size the flow's `ax3`/`ax5` tag names (one size per run); then they are
#    the only flows that run (every other flow would be judged under dark/AX), and without the variable they stay out (they would pass at the normal size
#    without proving the AX layout).
has_tag() { grep -qE "^tags:.*(,|\[)[[:space:]]*$2[[:space:]]*(,|\])" "$1"; }
# Prints why a flow file is left out of this run (nothing when it runs).
skip_reason() {
  local f=$1
  if has_tag "$f" stale; then echo "stale"; return 0; fi
  if [ -n "${RUN_MANUAL_AX:-}" ]; then
    has_tag "$f" manual-ax || { echo "not manual-ax, and RUN_MANUAL_AX=1 runs only manual-ax flows"; return 0; }
  elif has_tag "$f" manual-ax; then
    echo "manual-ax, set RUN_MANUAL_AX=1 after the manual simulator setup"; return 0
  fi
  if [ -z "${E2E_EMAIL:-}" ] && has_tag "$f" e2e; then echo "e2e-tagged, E2E_EMAIL is not set"; return 0; fi
  return 1
}
exclude_tags="stale"
tag_args=()
# The text size a manual-ax flow is built for, named by its `ax3` / `ax5` tag.
ax_size_for() {
  if has_tag "$1" ax5; then echo accessibility-extra-extra-extra-large
  elif has_tag "$1" ax3; then echo accessibility-extra-large
  else return 1; fi
}
if [ -n "${RUN_MANUAL_AX:-}" ]; then
  want=()
  files=(); for f in "${@:-flows}"; do if [ -d "$f" ]; then files+=("$f"/*.yaml); else files+=("$f"); fi; done
  for f in "${files[@]}"; do
    skip_reason "$f" >/dev/null && continue
    size=$(ax_size_for "$f") || { echo "run.sh: $f is manual-ax but carries no ax3/ax5 tag naming its text size"; exit 6; }
    case " ${want[*]-} " in *" $size "*) ;; *) want+=("$size") ;; esac
  done
  if [ ${#want[@]} -gt 1 ]; then
    echo "run.sh: the selected manual-ax flows need different text sizes (${want[*]}) - run them one at a time"; exit 6
  fi
  if [ ${#want[@]} -eq 1 ]; then
    appearance=$(xcrun simctl ui "$udid" appearance 2>/dev/null || true)
    text_size=$(xcrun simctl ui "$udid" content_size 2>/dev/null || true)
    if [ "$appearance/$text_size" != "dark/${want[0]}" ]; then
      echo "run.sh: RUN_MANUAL_AX=1 but the simulator reads appearance '${appearance:-unknown}' and text size '${text_size:-unknown}';" \
           "the selected flow needs dark and ${want[0]} (see its header)."; exit 5
    fi
  fi
  tag_args=(--include-tags=manual-ax)
else
  exclude_tags="$exclude_tags,manual-ax"
fi
e2e_args=()
if [ -n "${E2E_EMAIL:-}" ]; then
  e2e_args=(-e "E2E_EMAIL=$E2E_EMAIL")
  if [ -n "${E2E_PASSWORD:-}" ]; then e2e_args+=(-e "E2E_PASSWORD=$E2E_PASSWORD"); fi
  if [ -n "${E2E_EMAIL_B:-}" ]; then e2e_args+=(-e "E2E_EMAIL_B=$E2E_EMAIL_B"); fi
  if [ -n "${E2E_PASSWORD_B:-}" ]; then e2e_args+=(-e "E2E_PASSWORD_B=$E2E_PASSWORD_B"); fi
  echo "run.sh: E2E_EMAIL is set - e2e-tagged flows included"
else
  exclude_tags="e2e,$exclude_tags"
  echo "run.sh: E2E_EMAIL is not set - e2e-tagged flows excluded"
fi
e2e_args+=(--exclude-tags="$exclude_tags" ${tag_args[@]+"${tag_args[@]}"})
# Purchase flows load their plans from RevenueCat with the key baked into the build from the gitignored
# Secrets.local.xcconfig. A build without it shows "Couldn't load plans" and every PAY flow fails on the CTA,
# which reads as three app bugs; stop here with the cause instead. Presence only, the value is never printed.
secrets_file=${SECRETS_FILE:-../Config/Secrets.local.xcconfig}
selects_pay_flow() {
  local f files=()
  [ $# -gt 0 ] || set -- flows
  for f in "$@"; do
    if [ -d "$f" ]; then files+=("$f"/*.yaml); else files+=("$f"); fi
  done
  for f in "${files[@]}"; do
    case "$(basename "$f")" in TC-PAY-*) ;; *) continue ;; esac
    # A flow the run leaves out anyway needs no plans.
    skip_reason "$f" >/dev/null || return 0
  done
  return 1
}
if selects_pay_flow "$@" && ! grep -qE '^[[:space:]]*REVENUECAT_PUBLIC_SDK_KEY[[:space:]]*=[[:space:]]*[^[:space:]/]' "$secrets_file" 2>/dev/null; then
  echo "run.sh: TC-PAY-* flows selected but REVENUECAT_PUBLIC_SDK_KEY is missing or empty in $secrets_file -" \
       "build the app with the key first (see REVENUECAT_SETUP.md), or run the other flows."
  exit 4
fi
# Reinstalls leave dead app containers behind; drop them after every run (this simulator only, disk is tight).
cleanup_dead_containers() {
  purge_attachments
  case "$udid" in CF871F97*) return 0 ;; esac
  rm -rf "$HOME/Library/Developer/CoreSimulator/Devices/$udid/data/Library/Caches/com.apple.containermanagerd/Dead/"* 2>/dev/null || true
}
trap cleanup_dead_containers EXIT
run() { maestro --device "$udid" test -e APP_ID=posing.camera.app "${e2e_args[@]}" "$@"; }
# Flow files handed over one by one (the shot loop, or an explicit list from scripts/affected-tests.sh) are
# filtered here: maestro's tag filter would leave an invocation with no flow in it, which reads as a failed run.
# Directories go to maestro as they are and its tag filter applies.
if [ -z "${SHOTS_DIR:-}" ]; then
  targets=()
  for f in "${@:-flows}"; do
    if [ -d "$f" ]; then targets+=("$f"); continue; fi
    if reason=$(skip_reason "$f"); then echo "run.sh: skipping $f ($reason)"; else targets+=("$f"); fi
  done
  if [ ${#targets[@]} -eq 0 ]; then echo "run.sh: no flow left to run"; exit 0; fi
  run "${targets[@]}"
  exit $?
fi
mkdir -p "$SHOTS_DIR"; rc=0; skipped=0
[ $# -gt 0 ] || set -- flows/*.yaml
for f in "$@"; do
  if reason=$(skip_reason "$f"); then
    echo "run.sh: skipping $f ($reason)"
    case "$reason" in e2e*) skipped=$((skipped + 1)) ;; esac
    continue
  fi
  run "$f" && xcrun simctl io "$udid" screenshot "$SHOTS_DIR/$(basename "$f" .yaml).png" >/dev/null 2>&1 || rc=1
done
if [ "$skipped" -gt 0 ]; then
  echo "run.sh: skipped $skipped e2e-tagged flow(s) - export E2E_EMAIL to run them"
fi
exit $rc
