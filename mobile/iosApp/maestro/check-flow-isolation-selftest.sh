#!/usr/bin/env bash
# Proves each isolation guard goes red on the pattern it exists for, using throwaway fixtures (no simulator).
set -uo pipefail
cd "$(dirname "$0")"
guard=$PWD/check-flow-isolation.py
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
fails=0
# fixture <name> <expected: pass|fail> <flow body> [<subflow-file>=<body> ...]
fixture() {
  local name=$1 expect=$2 flow=$3; shift 3
  local d=$work/$name; mkdir -p "$d/flows" "$d/subflows"
  printf '%s\n' "$flow" > "$d/flows/TC-X-001-fixture.yaml"
  local kv; for kv in "$@"; do printf '%s\n' "${kv#*=}" > "$d/${kv%%=*}"; done
  local out; out=$(python3 -I "$guard" "$d" 2>&1); local rc=$?
  [ -z "${VERBOSE:-}" ] || echo "$out" | sed 's/^/      /' | cut -c1-130
  local got=pass; [ $rc -eq 0 ] || got=fail
  if [ "$got" = "$expect" ]; then echo "ok    $name ($expect)"; else echo "WRONG $name: expected $expect, got $got"; fails=$((fails + 1)); fi
}
clean='launchApp:
    clearState: true
    clearKeychain: true'
hdr() { printf 'appId: x\ntags: [TC-X-001, %s]\n---\n' "$1"; }
sub_clean="appId: x
---
- $clean"
sub_login="appId: x
---
- inputText: \${E2E_EMAIL}"
fixture clean-inline pass "$(hdr p1)
- $clean"
fixture clean-via-subflow pass "$(hdr p1)
- runFlow: ../subflows/clean.yaml" subflows/clean.yaml="$sub_clean"
fixture clean-via-wrapper-subflow pass "$(hdr p1)
- runFlow: ../subflows/wrap.yaml" subflows/wrap.yaml="appId: x
---
- runFlow: clean.yaml" subflows/clean.yaml="$sub_clean"
fixture env-assert-before-launch pass "$(hdr 'p1, e2e')
- assertTrue:
    condition: \${E2E_EMAIL != null}
- $clean"
fixture tap-before-clean-launch fail "$(hdr p1)
- tapOn: Settings
- $clean"
fixture bare-launch-then-tap fail "$(hdr p1)
- launchApp
- tapOn: Settings"
fixture launch-without-keychain fail "$(hdr p1)
- launchApp:
    clearState: true"
fixture conditional-clean-launch fail "$(hdr p1)
- runFlow:
    when:
      visible: Welcome
    file: ../subflows/clean.yaml" subflows/clean.yaml="$sub_clean"
fixture subflow-taps-before-its-launch fail "$(hdr p1)
- runFlow: ../subflows/late.yaml" subflows/late.yaml="appId: x
---
- tapOn: Settings
- $clean"
fixture comment-names-clean-subflow fail "$(hdr p1)
# was: launch.yaml
- runFlow: ../subflows/relaunch.yaml" subflows/relaunch.yaml="appId: x
---
- launchApp:
    stopApp: true"
fixture login-direct-untagged fail "$(hdr p1)
- $clean
- inputText: \${E2E_EMAIL}"
fixture login-direct-tagged pass "$(hdr 'p1, e2e')
- $clean
- inputText: \${E2E_EMAIL}"
fixture login-two-levels-untagged fail "$(hdr p1)
- $clean
- runFlow: ../subflows/wrap.yaml" subflows/wrap.yaml="appId: x
---
- runFlow: login.yaml" subflows/login.yaml="$sub_login"
fixture login-via-trailing-comment fail "$(hdr p1)
- $clean
- runFlow: ../subflows/login.yaml # sign in" subflows/login.yaml="$sub_login"
fixture login-via-file-key fail "$(hdr p1)
- $clean
- runFlow:
    file: ../subflows/login.yaml" subflows/login.yaml="$sub_login"
fixture login-in-onflowstart fail "appId: x
tags: [TC-X-001, p1]
onFlowStart:
  - runFlow: ../subflows/login.yaml
---
- $clean" subflows/login.yaml="$sub_login"
fixture login-in-inline-commands fail "$(hdr p1)
- $clean
- runFlow:
    commands:
      - inputText: \${E2E_EMAIL}"
fixture login-directly-in-hook fail "appId: x
tags: [TC-X-001, p1]
onFlowStart:
  - inputText: \${E2E_EMAIL}
---
- $clean"
fixture runs-an-e2e-flow-from-flows fail "$(hdr p1)
- $clean
- runFlow: TC-X-002-login.yaml" flows/TC-X-002-login.yaml="appId: x
tags: [TC-X-002, e2e]
---
- $clean
- inputText: \${E2E_EMAIL}"
fixture login-only-in-comment pass "$(hdr p1)
- $clean
# E2E_EMAIL is mentioned here only"
fixture include-loop-terminates pass "$(hdr p1)
- $clean
- runFlow: ../subflows/a.yaml" subflows/a.yaml="appId: x
---
- runFlow: b.yaml" subflows/b.yaml="appId: x
---
- runFlow: a.yaml"
[ $fails -eq 0 ] && echo "isolation guard selftest OK" || { echo "$fails fixture(s) wrong"; exit 1; }
