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
# Isolation guards, over the YAML with comment lines dropped (a mention in a comment is not a step):
#  - every flow starts from a clean launch: its first step is a launchApp with clearState and clearKeychain, or a
#    subflow whose own launchApp does both (flows share one simulator and one run);
#  - a flow that needs the QA account (E2E_* in its own steps or in any subflow it runs, however deep) carries the
#    `e2e` tag, or run.sh cannot filter it out when the credentials are unset and it fails on its first command.
python3 -I - <<'PY' || rc=1
import glob, os, re

def steps(path):
    return [l for l in open(path).read().split('\n---\n', 1)[-1].split('\n') if not l.lstrip().startswith('#')]

def runs(lines):
    out = []
    for i, l in enumerate(lines):
        m = re.search(r'runFlow:\s*(?:(\S+\.yaml))?\s*$', l) or re.search(r'^\s*file:\s*(\S+\.yaml)', l)
        if m and m.group(1): out.append(os.path.basename(m.group(1)))
    return out

sub = {os.path.basename(p): steps(p) for p in glob.glob('subflows/*.yaml')}

def launch_block(lines, i):
    indent = len(lines[i]) - len(lines[i].lstrip())
    block = []
    for l in lines[i + 1:]:
        if l.strip() and len(l) - len(l.lstrip()) <= indent: break
        block.append(l)
    return '\n'.join(block)

def clean_launch(lines):
    for i, l in enumerate(lines):
        if 'launchApp:' in l:
            b = launch_block(lines, i)
            return 'clearState: true' in b and 'clearKeychain: true' in b
    return False

def first_step_clean(lines):
    for i, l in enumerate(lines):
        if 'launchApp:' in l: return clean_launch(lines[i:])
        r = runs([l] + lines[i + 1:i + 3])
        if re.search(r'runFlow:', l):
            return bool(r) and clean_launch(sub.get(r[0], []))
    return False

def uses_e2e(lines, seen=()):
    if any('E2E_' in l for l in lines): return True
    return any(n not in seen and uses_e2e(sub.get(n, []), seen + (n,)) for n in runs(lines))

bad = 0
for f in sorted(glob.glob('flows/*.yaml')):
    lines = steps(f)
    if not first_step_clean(lines):
        print('FAIL %s: does not start with a launch that clears state and keychain' % f); bad = 1
    tagged = re.search(r'^tags:.*[\[,]\s*e2e\s*[\],]', open(f).read(), re.M)
    if uses_e2e(lines) and not tagged:
        print('FAIL %s: uses the E2E account (directly or through a subflow) but has no e2e tag' % f); bad = 1
raise SystemExit(bad)
PY
[ $rc -eq 0 ] && echo "traceability OK ($(ls flows | wc -l | tr -d ' ') flows)"
exit $rc
