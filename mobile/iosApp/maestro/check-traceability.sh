#!/usr/bin/env bash
# Fails if a flow is untracked, an automated case has no flow, a flow names an unknown case, or flow/case mapping is not 1:1.
set -euo pipefail
cd "$(dirname "$0")"
cases=../../../docs/qa/test-cases
rc=0
dup=$(grep -hoE '^\| TC-[A-Z]+-[0-9]+' $cases/*.md | tr -d '| ' | sort | uniq -d)
[ -z "$dup" ] || { echo "FAIL duplicate case IDs: $dup"; rc=1; }
auto=$(grep -hoE '^\| (TC-[A-Z]+-[0-9]+) \|.*\| automated: [^ |]+' $cases/*.md | sed -E 's/^\| (TC-[A-Z]+-[0-9]+) .*automated: ([^ |]+)/\1 \2/')
all=$(grep -hoE '^\| TC-[A-Z]+-[0-9]+' $cases/*.md | tr -d '| ')
for f in flows/*.yaml; do
  id=$(basename "$f" | grep -oE '^TC-[A-Z]+-[0-9]+')
  [ "$(ls flows | grep -c "^$id-" | tr -d ' ')" = 1 ] || { echo "FAIL $id: more than one flow"; rc=1; }
  head -1 "$f" | grep -qE "^# $id .+" || { echo "FAIL $f: first line must be '# $id <title>'"; rc=1; }
  echo "$all" | grep -qx "$id" || { echo "FAIL $f: unknown case $id"; rc=1; }
  grep -qE "^tags: \[$id(,|\])" "$f" || { echo "FAIL $f: tags must start with $id"; rc=1; }
  echo "$auto" | grep -qx "$id $(basename "$f")" || { echo "FAIL $f: case $id is not marked 'automated: $(basename "$f")'"; rc=1; }
done
while read -r id file; do
  [ -z "$id" ] && continue
  [ -f "flows/$file" ] || { echo "FAIL $id: flow flows/$file missing"; rc=1; }
done <<< "$auto"
# Every flow and subflow must be committed, or a clean checkout breaks the traceability table (QA_ALLOW_UNTRACKED=1 while drafting).
if [ -z "${QA_ALLOW_UNTRACKED:-}" ]; then
  for f in flows/*.yaml subflows/*.yaml; do
    git ls-files --error-unmatch "$f" >/dev/null 2>&1 || { echo "FAIL $f: not tracked by git"; rc=1; }
  done
fi
# Flows share one simulator and one run, so each must start from a clean container and keychain: its first step is either a
# subflow whose launchApp clears both, or an inline launchApp that clears state.
clean_subflows=$(grep -l 'clearState: true' subflows/*.yaml | xargs grep -l 'clearKeychain: true' | xargs -n1 basename)
for f in flows/*.yaml; do
  body=$(sed -n '/^---$/,$p' "$f")
  sub=$(printf '%s\n' "$body" | grep -m1 -oE '[A-Za-z0-9_-]+\.yaml' || true)
  if [ -n "$sub" ] && printf '%s\n' "$body" | grep -nE 'launchApp:|runFlow' | head -1 | grep -q 'runFlow'; then
    echo "$clean_subflows" | grep -qx "$sub" || { echo "FAIL $f: first step $sub does not clear state and keychain"; rc=1; }
  else
    printf '%s\n' "$body" | grep -A2 -m1 'launchApp:' | grep -q 'clearState: true' || { echo "FAIL $f: does not start with a clean launch"; rc=1; }
  fi
done
# A flow that needs the QA account (E2E_* in its own steps, or in a subflow it runs) must carry the `e2e` tag, or
# run.sh cannot filter it out when the credentials are not set and it fails on its first command.
login_subflows=$(for s in subflows/*.yaml; do grep -vE '^[[:space:]]*#' "$s" | grep -q 'E2E_' && basename "$s"; done || true)
for f in flows/*.yaml; do
  needs=""
  grep -vE '^[[:space:]]*#' "$f" | grep -q 'E2E_' && needs=yes
  for s in $login_subflows; do grep -vE '^[[:space:]]*#' "$f" | grep -qF "$s" && needs=yes; done
  [ -z "$needs" ] || grep -qE '^tags:.*[[,][[:space:]]*e2e[[:space:]]*[],]' "$f" || { echo "FAIL $f: uses the E2E account but has no e2e tag"; rc=1; }
done
[ $rc -eq 0 ] && echo "traceability OK ($(ls flows | wc -l | tr -d ' ') flows)"
exit $rc
