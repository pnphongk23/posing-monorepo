#!/usr/bin/env bash
#
# affected-tests.sh — pick the tests a git diff can affect, from docs/qa/test-impact-map.yaml.
#
# Usage:
#   scripts/affected-tests.sh <base-ref> [--worktree] [--pre-merge] [--json] [--map <file>]
#
#   <base-ref>   diff is `git diff <base-ref>...HEAD` (committed changes since the merge base)
#   --worktree   also count uncommitted changes (staged, unstaged, untracked)
#   --pre-merge  when anything iOS is selected, also add every p0 Maestro flow (merge smoke)
#   --json       print one JSON object instead of KEY=value lines
#   --map FILE   impact map to use (default: docs/qa/test-impact-map.yaml in the repo root)
#
# stdout, one KEY=value per line (warnings such as `unmapped: <path>` go to stderr):
#   IOS_VERIFY_ONLY_TESTING  comma-separated unit test classes, FULL (shared area or unmapped file) or NONE
#   MAESTRO_FLOWS            space-separated repo-relative flow files ("" = none)
#   SERVER_CMD               shell command for the pose-extract server tests ("" = none)
# Exit: 0 ok, 1 bad base ref / repo / map, 2 usage.
# Feed it back: IOS_VERIFY_AFFECTED_BASE=<ref> scripts/ios-verify.sh, then
# `mobile/iosApp/maestro/run.sh <udid> $MAESTRO_FLOWS` (paths relative to the repo root).
set -euo pipefail
exec python3 -I - "$@" <<'PY'
import fnmatch
import json
import os
import re
import subprocess
import sys

APP_TESTS = "mobile/iosApp/iosAppTests"
MAESTRO_DIR = "mobile/iosApp/maestro"
FLOWS_DIR = MAESTRO_DIR + "/flows"
USAGE = ("usage: affected-tests.sh <base-ref> [--worktree] [--pre-merge] [--json] [--map <file>]")


def die(code, msg):
    print("affected-tests: " + msg, file=sys.stderr)
    sys.exit(code)


def parse_args(argv):
    opts = {"base": None, "worktree": False, "pre_merge": False, "json": False, "map": None}
    it = iter(argv)
    for arg in it:
        if arg in ("-h", "--help"):
            print(USAGE)
            sys.exit(0)
        elif arg == "--worktree":
            opts["worktree"] = True
        elif arg == "--pre-merge":
            opts["pre_merge"] = True
        elif arg == "--json":
            opts["json"] = True
        elif arg == "--map":
            opts["map"] = next(it, None)
            if not opts["map"]:
                die(2, "--map needs a file\n" + USAGE)
        elif arg.startswith("-"):
            die(2, "unknown option '%s'\n%s" % (arg, USAGE))
        elif opts["base"] is None:
            opts["base"] = arg
        else:
            die(2, "unexpected argument '%s'\n%s" % (arg, USAGE))
    if opts["base"] is None:
        die(2, "missing <base-ref>\n" + USAGE)
    return opts


def git(root, *args):
    res = subprocess.run(["git", *args], cwd=root, capture_output=True)
    if res.returncode != 0:
        die(1, "git %s failed: %s" % (" ".join(args), res.stderr.decode(errors="replace").strip()))
    return res.stdout.decode(errors="replace")


# ---- map reader: the small YAML subset documented in the map header -------------------------

def scalar(text):
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        return text[1:-1]
    return text


def strip_comment(line):
    out, quote = "", None
    for ch in line:
        if quote:
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "#":
            break
        out += ch
    return out.rstrip()


def parse_map(path):
    try:
        raw = open(path).read().splitlines()
    except OSError as exc:
        die(1, "cannot read map %s: %s" % (path, exc))
    lines = []
    for line in raw:
        clean = strip_comment(line)
        if clean.strip():
            lines.append((len(clean) - len(clean.lstrip(" ")), clean.strip()))

    def block(i, indent):
        if i < len(lines) and lines[i][1].startswith("- "):
            items = []
            while i < len(lines) and lines[i][0] == indent and lines[i][1].startswith("- "):
                items.append(scalar(lines[i][1][2:]))
                i += 1
            return items, i
        node = {}
        while i < len(lines) and lines[i][0] == indent:
            key, sep, rest = lines[i][1].partition(":")
            if not sep:
                die(1, "map line not understood: %r" % lines[i][1])
            key, rest = key.strip(), rest.strip()
            i += 1
            if rest.startswith("["):
                node[key] = [scalar(x) for x in rest.strip("[]").split(",") if x.strip()]
            elif rest:
                node[key] = scalar(rest)
            elif i < len(lines) and lines[i][0] > indent:
                node[key], i = block(i, lines[i][0])
            else:
                node[key] = []
        return node, i

    tree, _ = block(0, 0)
    return tree


def glob_re(pattern):
    out, i = "", 0
    while i < len(pattern):
        if pattern.startswith("**", i):
            out += ".*"
            i += 2
        elif pattern[i] == "*":
            out += "[^/]*"
            i += 1
        elif pattern[i] == "?":
            out += "[^/]"
            i += 1
        else:
            out += re.escape(pattern[i])
            i += 1
    return re.compile("^" + out + "$")


def matches_any(path, patterns):
    return any(glob_re(p).match(path) for p in patterns)


# ---- diff -----------------------------------------------------------------------------------

def changed_files(root, base, worktree):
    probe = subprocess.run(["git", "rev-parse", "--verify", "--quiet", base + "^{commit}"],
                           cwd=root, capture_output=True)
    if probe.returncode != 0:
        die(1, "base ref '%s' does not resolve to a commit" % base)
    names = set(git(root, "diff", "--name-only", "--no-renames", "-z", base + "...HEAD").split("\0"))
    if worktree:
        names |= set(git(root, "diff", "--name-only", "--no-renames", "-z", "HEAD").split("\0"))
        names |= set(git(root, "ls-files", "-z", "--others", "--exclude-standard").split("\0"))
    return sorted(n for n in names if n)


def tags_of(path):
    try:
        with open(path) as fh:
            for line in fh:
                if line.startswith("tags:"):
                    return set(re.findall(r"[\w-]+", line[5:]))
    except OSError:
        pass
    return set()


def main():
    opts = parse_args(sys.argv[1:])
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if top.returncode != 0:
        die(1, "not inside a git repository")
    root = top.stdout.strip()
    tree = parse_map(opts["map"] or os.path.join(root, "docs/qa/test-impact-map.yaml"))
    ignore = tree.get("ignore", [])
    shared = tree.get("shared", [])
    always = tree.get("always", [])
    areas = tree.get("areas", {})
    server_root = (tree.get("server") or {}).get("root", "").rstrip("/")

    classes_on_disk = set()
    for dirpath, _, files in os.walk(os.path.join(root, APP_TESTS)):
        classes_on_disk |= {f[:-6] for f in files if f.endswith("Tests.swift")}
    flows_on_disk = sorted(f for f in os.listdir(os.path.join(root, FLOWS_DIR))
                           if f.endswith(".yaml")) if os.path.isdir(os.path.join(root, FLOWS_DIR)) else []

    def area_tests(area):
        pats = area.get("tests", [])
        return {c for c in classes_on_disk if any(fnmatch.fnmatchcase(c, p) for p in pats)}

    def area_flows(area):
        pats = area.get("flows", [])
        return {f for f in flows_on_disk if any(fnmatch.fnmatchcase(f[:-5], p) for p in pats)}

    full = want_p0 = False
    hit_areas, direct_classes, direct_flows = set(), set(), set()
    server_related, server_full = [], False
    for path in changed_files(root, opts["base"], opts["worktree"]):
        exists = os.path.exists(os.path.join(root, path))
        if matches_any(path, ignore):
            continue
        if server_root and path.startswith(server_root + "/"):
            rel = path[len(server_root) + 1:]
            if rel.startswith(("src/", "test/", "tests/")) and rel.endswith((".ts", ".js", ".mjs")) and exists:
                server_related.append(rel)
            else:
                server_full = True
            continue
        if path.startswith(FLOWS_DIR + "/") and path.endswith(".yaml"):
            if exists:
                direct_flows.add(os.path.basename(path))
            continue
        if path.startswith(MAESTRO_DIR + "/"):
            want_p0 = True
            continue
        if path.startswith(APP_TESTS + "/") and path.endswith(".swift"):
            name = os.path.basename(path)[:-6]
            if name.endswith("Tests"):
                if exists:
                    direct_classes.add(name)
                continue
            owners = {a for a, spec in areas.items()
                      if any(fnmatch.fnmatchcase(name, p) for p in spec.get("tests", []))}
            if owners:
                hit_areas |= owners
                continue
        if matches_any(path, shared):
            full = True
            continue
        owners = {a for a, spec in areas.items() if matches_any(path, spec.get("source", []))}
        if owners:
            hit_areas |= owners
            continue
        print("unmapped: " + path, file=sys.stderr)
        full = True

    classes, flows = set(direct_classes), set(direct_flows)
    for a in hit_areas:
        classes |= area_tests(areas[a])
        flows |= area_flows(areas[a])
    if hit_areas:
        classes |= {c for c in always if c in classes_on_disk}

    p0 = {f for f in flows_on_disk if "p0" in tags_of(os.path.join(root, FLOWS_DIR, f))}
    if full:
        ios, flows = "FULL", set(p0)
    else:
        ios = ",".join(sorted(classes)) if classes else "NONE"
        if want_p0 or (opts["pre_merge"] and (classes or flows)):
            flows |= p0

    server_cmd = ""
    if server_full:
        server_cmd = "cd %s && npx vitest run" % server_root
    elif server_related:
        server_cmd = "cd %s && npx vitest related --run %s" % (server_root, " ".join(sorted(set(server_related))))

    result = {
        "IOS_VERIFY_ONLY_TESTING": ios,
        "MAESTRO_FLOWS": " ".join(sorted("%s/%s" % (FLOWS_DIR, f) for f in flows)),
        "SERVER_CMD": server_cmd,
    }
    if opts["json"]:
        print(json.dumps(result, indent=2))
    else:
        for key, value in result.items():
            print("%s=%s" % (key, value))


main()
PY
