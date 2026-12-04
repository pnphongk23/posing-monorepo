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

APP_SRC = "mobile/iosApp/iosApp"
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


# ---- Swift scanning -------------------------------------------------------------------------

MIN_TYPE_LEN = 4
DECL = re.compile(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|internal|private|fileprivate|final|open|indirect)\s+)*"
                  r"(?:class|struct|enum|protocol|actor|typealias)\s+(\w+)", re.M)
EXTENSION = re.compile(r"^(?:(?:public|internal|private|fileprivate)\s+)?extension\s+([\w.]+)", re.M)
CLASS_DECL = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:public|internal|final|open)\s+)*class\s+(\w+)\s*:\s*([^{]+)\{", re.M)
BLOCK_COMMENT = re.compile(r"/\*.*?\*/", re.S)
LINE_COMMENT = re.compile(r"//[^\n]*")


def strip_comments(text):
    return LINE_COMMENT.sub("", BLOCK_COMMENT.sub("", text))


def declared_and_extended(text):
    code = strip_comments(text)
    declared = {n for n in DECL.findall(code) if len(n) >= MIN_TYPE_LEN}
    extended = {e.split(".")[-1] for e in EXTENSION.findall(code)}
    return declared, {e for e in extended if len(e) >= MIN_TYPE_LEN}


def class_bases(text):
    return {m.group(1): [b.strip() for b in m.group(2).split(",")] for m in CLASS_DECL.finditer(strip_comments(text))}


def test_classes_of(decls):
    """XCTestCase classes: direct subclasses plus classes inheriting from another such class."""
    found = {n for n, bases in decls.items() if "XCTestCase" in bases}
    grew = True
    while grew:
        grew = False
        for n, bases in decls.items():
            if n not in found and any(b in found for b in bases):
                found.add(n)
                grew = True
    return found


def read(root, path):
    try:
        with open(os.path.join(root, path), errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def show(root, rev, path):
    res = subprocess.run(["git", "show", "%s:%s" % (rev, path)], cwd=root, capture_output=True)
    return res.stdout.decode(errors="replace") if res.returncode == 0 else ""


YAML_REF = re.compile(r"(?:runFlow|file):\s*['\"]?([^\s'\"]+\.ya?ml)")


def flow_closure(root, changed_maestro):
    """Flow files that run (directly or through nested subflows) any of the changed maestro files."""
    maestro = os.path.join(root, MAESTRO_DIR)
    refs = {}
    for sub in ("flows", "subflows"):
        d = os.path.join(maestro, sub)
        for name in sorted(os.listdir(d)) if os.path.isdir(d) else []:
            if not name.endswith((".yaml", ".yml")):
                continue
            path = os.path.join(d, name)
            with open(path, errors="replace") as fh:
                targets = {os.path.normpath(os.path.join(d, t)) for t in YAML_REF.findall(fh.read())}
            refs[os.path.normpath(path)] = targets
    hit = {os.path.normpath(os.path.join(root, c)) for c in changed_maestro}
    grew = True
    while grew:
        grew = False
        for path, targets in refs.items():
            if path not in hit and targets & hit:
                hit.add(path)
                grew = True
    flows_dir = os.path.normpath(os.path.join(root, FLOWS_DIR))
    return {os.path.basename(h) for h in hit if os.path.dirname(h) == flows_dir}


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
    script_tests = tree.get("script_tests", [])
    areas = tree.get("areas", {})
    server_root = (tree.get("server") or {}).get("root", "").rstrip("/")
    files = changed_files(root, opts["base"], opts["worktree"])
    mb = subprocess.run(["git", "merge-base", opts["base"], "HEAD"], cwd=root, capture_output=True, text=True)
    old_rev = mb.stdout.strip() or opts["base"]

    # every swift file on disk: sources and tests
    texts = {}
    for sub in (APP_SRC, APP_TESTS):
        for dirpath, _, names in os.walk(os.path.join(root, sub)):
            for name in names:
                if name.endswith(".swift"):
                    rel = os.path.relpath(os.path.join(dirpath, name), root)
                    texts[rel] = read(root, rel)
    decls = {}
    for rel, text in texts.items():
        if rel.startswith(APP_TESTS + "/"):
            decls.update(class_bases(text))
    all_test_classes = test_classes_of(decls)
    file_classes = {}  # test file -> XCTestCase classes it declares
    for rel, text in texts.items():
        if rel.startswith(APP_TESTS + "/"):
            mine = set(class_bases(text)) & all_test_classes
            if mine:
                file_classes[rel] = mine

    flows_on_disk = sorted(f for f in os.listdir(os.path.join(root, FLOWS_DIR))
                           if f.endswith(".yaml")) if os.path.isdir(os.path.join(root, FLOWS_DIR)) else []

    def area_files(area):
        pats = area.get("tests", [])
        return {rel for rel in file_classes
                if any(fnmatch.fnmatchcase(os.path.basename(rel)[:-6], p) for p in pats)}

    def area_flows(area):
        pats = area.get("flows", [])
        return {f for f in flows_on_disk if any(fnmatch.fnmatchcase(f[:-5], p) for p in pats)}

    full = want_p0 = script_flag = False
    hit_areas, flows = set(), set()
    test_files = set()           # test files whose classes are selected
    scan = []                    # (path, is_test_file) changed swift files whose dependents we look up
    changed_maestro = []
    server_related, server_full = [], False
    for path in files:
        exists = os.path.exists(os.path.join(root, path))
        if matches_any(path, script_tests):
            script_flag = True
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
                flows.add(os.path.basename(path))
            continue
        if path.startswith(MAESTRO_DIR + "/"):
            want_p0 = True
            if path.endswith((".yaml", ".yml")):
                changed_maestro.append(path)
            continue
        if path.startswith(APP_TESTS + "/") and path.endswith(".swift"):
            scan.append((path, True))
            if exists:
                test_files.add(path)
            continue
        if matches_any(path, shared):
            full = True
            continue
        owners = {a for a, spec in areas.items() if matches_any(path, spec.get("source", []))}
        if owners:
            hit_areas |= owners
            if path.endswith(".swift"):
                scan.append((path, False))
            continue
        print("unmapped: " + path, file=sys.stderr)
        full = True

    if changed_maestro:
        flows |= flow_closure(root, changed_maestro)

    # One hop of dependents by type name: tests that mention a type declared (or extended) in a
    # changed file, and the areas of the source files that mention it.
    helper_queue = []
    seen_helpers = set()
    for path, is_test in scan:
        versions = [read(root, path), show(root, "HEAD", path), show(root, old_rev, path)]
        declared, extended = set(), set()
        declares_tests = False
        for text in versions:
            d, e = declared_and_extended(text)
            declared |= d
            extended |= e
            declares_tests = declares_tests or bool(set(class_bases(text)) & all_test_classes) or \
                any("XCTestCase" in b for b in class_bases(text).values())
        if not declared and not (is_test and declares_tests):
            print("no type declared in %s: cannot find its dependents, running FULL" % path, file=sys.stderr)
            full = True
            continue
        helper_queue.append((path, declared | extended))

    while helper_queue:
        path, names = helper_queue.pop()
        if not names:
            continue
        rx = re.compile(r"\b(?:%s)\b" % "|".join(sorted(map(re.escape, names))))
        for rel, text in texts.items():
            if rel == path or not rx.search(text):
                continue
            if rel.startswith(APP_TESTS + "/"):
                if rel in file_classes:
                    test_files.add(rel)
                elif rel not in seen_helpers:
                    seen_helpers.add(rel)
                    d, _ = declared_and_extended(text)
                    helper_queue.append((rel, d))
            elif not matches_any(rel, shared):
                hit_areas |= {a for a, spec in areas.items() if matches_any(rel, spec.get("source", []))}

    for a in hit_areas:
        test_files |= area_files(areas[a])
        flows |= area_flows(areas[a])
    if hit_areas:
        test_files |= {rel for rel in file_classes
                       if any(fnmatch.fnmatchcase(os.path.basename(rel)[:-6], p) for p in always)}
    classes = set()
    for rel in test_files:
        if os.path.exists(os.path.join(root, rel)):
            classes |= file_classes.get(rel, set())

    p0 = {f for f in flows_on_disk if "p0" in tags_of(os.path.join(root, FLOWS_DIR, f))}
    if want_p0:
        flows |= p0
    flows = {f for f in flows if f in flows_on_disk}
    if full:
        ios, flows = "FULL", set(p0)
    elif opts["pre_merge"] and (classes or flows):
        ios, flows = "FULL", flows | p0
    else:
        ios = ",".join(sorted(classes)) if classes else "NONE"
        if opts["pre_merge"] and flows:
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
        "SCRIPT_TESTS": "python3 -I -m unittest discover -s scripts/tests" if script_flag else "",
    }
    if opts["json"]:
        print(json.dumps(result, indent=2))
    else:
        for key, value in result.items():
            print("%s=%s" % (key, value))


main()
PY
