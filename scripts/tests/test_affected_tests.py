"""Tests for scripts/affected-tests.sh and docs/qa/test-impact-map.yaml.

Run: python3 -I -m unittest discover -s scripts/tests -v
Fixture cases build a throwaway git repo and run the real script inside it with a fixture map.
"""
import fnmatch
import json
import os
import re
import subprocess
import tempfile
import unittest

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCRIPT = os.path.join(REPO, "scripts", "affected-tests.sh")
REAL_MAP = os.path.join(REPO, "docs", "qa", "test-impact-map.yaml")
IOS_VERIFY = os.path.join(REPO, "scripts", "ios-verify.sh")

APP = "mobile/iosApp/iosApp"
TESTS = "mobile/iosApp/iosAppTests"
FLOWS = "mobile/iosApp/maestro/flows"
SERVER = "web/services/pose-extract-server"

FIXTURE_MAP = f"""\
# fixture map
shared:
  - {APP}/Core/**
  - {APP}/Features/AppFeatureRoot.swift
  - "**/*.pbxproj"
  - scripts/ios-verify.sh
ignore:
  - docs/**
  - plans/**
  - ops/**
  - marketing/**
server:
  root: {SERVER}
areas:
  jobs:
    source: [{APP}/Features/Jobs/**]
    tests: [Jobs*, JobDetailLatencyTests]
    flows: [TC-EXT-*]
  camera:
    source: [{APP}/Features/Camera/**]
    tests: [CameraFeatureTests]
    flows: [TC-CAM-*]
"""

FIXTURE_FILES = {
    f"{APP}/Core/Network/APIClient.swift": "a",
    f"{APP}/Features/AppFeatureRoot.swift": "a",
    f"{APP}/Features/Jobs/JobsScreen.swift": "a",
    f"{APP}/Features/Jobs/Job Row View.swift": "a",
    f"{APP}/Features/Camera/CameraFeature.swift": "a",
    f"{TESTS}/Features/JobsScreenModelTests.swift": "a",
    f"{TESTS}/Features/JobsServiceTests.swift": "a",
    f"{TESTS}/Features/JobDetailLatencyTests.swift": "a",
    f"{TESTS}/Features/JobsFixtures.swift": "a",
    f"{TESTS}/Features/CameraFeatureTests.swift": "a",
    f"{FLOWS}/TC-EXT-001-consent-cancel.yaml": "tags: [TC-EXT-001, p0, e2e]\n",
    f"{FLOWS}/TC-EXT-003-extract-flag-off.yaml": "tags: [TC-EXT-003, p0]\n",
    f"{FLOWS}/TC-EXT-005-add-pose-form-validation.yaml": "tags: [TC-EXT-005, p1]\n",
    f"{FLOWS}/TC-CAM-001-use-pose-opens-camera.yaml": "tags: [TC-CAM-001, p0]\n",
    f"{FLOWS}/TC-SET-001-settings-about.yaml": "tags: [TC-SET-001, p1]\n",
    f"{SERVER}/src/routes/x.ts": "a",
    f"{SERVER}/package.json": "{}",
    "docs/readme.md": "a",
    "plans/p.md": "a",
    "scripts/ios-verify.sh": "a",
    "mobile/iosApp/iosApp.xcodeproj/project.pbxproj": "a",
}


def git(cwd, *args):
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True,
                   env={**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null"})


def write(root, rel, content="a"):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(content)


class Fixture:
    """Temp repo with FIXTURE_FILES committed on `main`; `base` is that commit."""

    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        git(self.root, "init", "-q", "-b", "main")
        git(self.root, "config", "user.email", "t@example.com")
        git(self.root, "config", "user.name", "t")
        for rel, content in FIXTURE_FILES.items():
            write(self.root, rel, content)
        self.map_path = os.path.join(self.root, "fixture-map.yaml")
        with open(self.map_path, "w") as fh:
            fh.write(FIXTURE_MAP)
        git(self.root, "add", "-A")
        git(self.root, "commit", "-q", "-m", "base")
        self.base = "HEAD"

    def commit(self, edits=(), deletes=(), moves=()):
        for rel in edits:
            write(self.root, rel, "changed\n")
        for rel in deletes:
            git(self.root, "rm", "-q", rel)
        for old, new in moves:
            os.makedirs(os.path.dirname(os.path.join(self.root, new)), exist_ok=True)
            git(self.root, "mv", old, new)
        git(self.root, "add", "-A")
        git(self.root, "commit", "-q", "-m", "change")

    def run(self, *args, base="HEAD~1", ok=True):
        proc = subprocess.run(
            ["bash", SCRIPT, base, "--map", self.map_path, *args],
            cwd=self.root, capture_output=True, text=True)
        if ok and proc.returncode != 0:
            raise AssertionError(f"affected-tests.sh exited {proc.returncode}: {proc.stderr.strip()}")
        out = {}
        for line in proc.stdout.splitlines():
            if "=" in line:
                key, _, value = line.partition("=")
                out[key] = value
        return proc, out

    def close(self):
        self.tmp.cleanup()


def flows(out):
    return sorted(os.path.basename(p) for p in out["MAESTRO_FLOWS"].split() if p)


def classes(out):
    return out["IOS_VERIFY_ONLY_TESTING"].split(",")


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.fx = Fixture()
        self.addCleanup(self.fx.close)

    def test_a1_feature_source_selects_its_classes_and_flows_not_full(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        proc, out = self.fx.run()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(classes(out), ["JobDetailLatencyTests", "JobsScreenModelTests", "JobsServiceTests"])
        self.assertEqual(flows(out), ["TC-EXT-001-consent-cancel.yaml", "TC-EXT-003-extract-flag-off.yaml",
                                      "TC-EXT-005-add-pose-form-validation.yaml"])

    def test_b1_core_is_full_with_all_p0_flows(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift"])
        proc, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.assertEqual(flows(out), ["TC-CAM-001-use-pose-opens-camera.yaml", "TC-EXT-001-consent-cancel.yaml",
                                      "TC-EXT-003-extract-flag-off.yaml"])

    def test_b2_pbxproj_is_full(self):
        self.fx.commit(edits=["mobile/iosApp/iosApp.xcodeproj/project.pbxproj"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_b3_root_view_and_verify_script_are_full(self):
        self.fx.commit(edits=[f"{APP}/Features/AppFeatureRoot.swift"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.fx.commit(edits=["scripts/ios-verify.sh"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_b4_shared_absorbs_area(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift", f"{APP}/Features/Jobs/JobsScreen.swift"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_c1_changed_test_file_selects_exactly_that_class(self):
        self.fx.commit(edits=[f"{TESTS}/Features/JobDetailLatencyTests.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["JobDetailLatencyTests"])
        self.assertEqual(flows(out), [])

    def test_c2_test_helper_selects_owning_area(self):
        self.fx.commit(edits=[f"{TESTS}/Features/JobsFixtures.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["JobDetailLatencyTests", "JobsScreenModelTests", "JobsServiceTests"])

    def test_d1_unmapped_file_is_full_with_warning(self):
        self.fx.commit(edits=["tools/random.txt"])
        proc, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.assertIn("unmapped: tools/random.txt", proc.stderr)

    def test_e1_docs_and_plans_only_is_none(self):
        self.fx.commit(edits=["docs/readme.md", "plans/p.md"])
        proc, out = self.fx.run()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(out["MAESTRO_FLOWS"], "")
        self.assertEqual(out["SERVER_CMD"], "")

    def test_e2_ignored_paths_do_not_widen_selection(self):
        self.fx.commit(edits=["docs/readme.md", f"{APP}/Features/Camera/CameraFeature.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["CameraFeatureTests"])

    def test_f1_server_source_gets_vitest_related(self):
        self.fx.commit(edits=[f"{SERVER}/src/routes/x.ts"])
        _, out = self.fx.run()
        self.assertIn("npx vitest related", out["SERVER_CMD"])
        self.assertIn("src/routes/x.ts", out["SERVER_CMD"])
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")

    def test_f2_server_package_json_runs_full_server_suite(self):
        self.fx.commit(edits=[f"{SERVER}/package.json"])
        _, out = self.fx.run()
        self.assertIn("npx vitest run", out["SERVER_CMD"])
        self.assertNotIn("related", out["SERVER_CMD"])

    def test_g_pre_merge_adds_every_p0_flow(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        _, plain = self.fx.run()
        _, merge = self.fx.run("--pre-merge")
        self.assertNotIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(plain))
        self.assertIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(merge))
        self.assertIn("TC-EXT-005-add-pose-form-validation.yaml", flows(merge))
        self.assertNotIn("TC-SET-001-settings-about.yaml", flows(merge))
        self.assertEqual(classes(merge), classes(plain))

    def test_g3_pre_merge_with_docs_only_stays_none(self):
        self.fx.commit(edits=["docs/readme.md"])
        _, out = self.fx.run("--pre-merge")
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(out["MAESTRO_FLOWS"], "")

    def test_h1_bad_base_ref_fails_and_names_it(self):
        proc, _ = self.fx.run(base="no-such-ref", ok=False)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("no-such-ref", proc.stderr)

    def test_h2_unknown_option_exits_2(self):
        self.fx.commit(edits=["docs/readme.md"])
        proc, _ = self.fx.run("--frobnicate", ok=False)
        self.assertEqual(proc.returncode, 2)

    def test_i1_file_name_with_spaces(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/Job Row View.swift"])
        proc, out = self.fx.run()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("JobsServiceTests", classes(out))

    def test_i2_deleted_source_file_selects_its_area(self):
        self.fx.commit(deletes=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        _, out = self.fx.run()
        self.assertIn("JobsServiceTests", classes(out))

    def test_i3_deleted_test_file_is_not_selected(self):
        self.fx.commit(deletes=[f"{TESTS}/Features/JobDetailLatencyTests.swift"],
                       edits=[f"{TESTS}/Features/CameraFeatureTests.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["CameraFeatureTests"])

    def test_i4_rename_across_areas_selects_both(self):
        self.fx.commit(moves=[(f"{APP}/Features/Jobs/JobsScreen.swift", f"{APP}/Features/Camera/JobsScreen.swift")])
        _, out = self.fx.run()
        self.assertIn("JobsServiceTests", classes(out))
        self.assertIn("CameraFeatureTests", classes(out))

    def test_j_worktree_flag_controls_uncommitted_changes(self):
        self.fx.commit(edits=["docs/readme.md"])
        write(self.fx.root, f"{APP}/Features/Jobs/JobsScreen.swift", "dirty\n")
        write(self.fx.root, f"{APP}/Features/Camera/NewFile.swift", "untracked\n")
        _, committed = self.fx.run()
        _, dirty = self.fx.run("--worktree")
        self.assertEqual(committed["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertIn("JobsServiceTests", classes(dirty))
        self.assertIn("CameraFeatureTests", classes(dirty))

    def test_k1_json_output(self):
        self.fx.commit(edits=[f"{SERVER}/src/routes/x.ts", f"{APP}/Features/Camera/CameraFeature.swift"])
        proc, _ = self.fx.run("--json")
        data = json.loads(proc.stdout)
        self.assertEqual(data["IOS_VERIFY_ONLY_TESTING"], "CameraFeatureTests")
        self.assertIn("npx vitest related", data["SERVER_CMD"])
        self.assertIn("MAESTRO_FLOWS", data)

    def test_o1_changed_flow_file_selects_that_flow_only(self):
        self.fx.commit(edits=[f"{FLOWS}/TC-CAM-001-use-pose-opens-camera.yaml"])
        _, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(flows(out), ["TC-CAM-001-use-pose-opens-camera.yaml"])

    def test_o2_shared_maestro_file_selects_all_p0_flows(self):
        self.fx.commit(edits=["mobile/iosApp/maestro/subflows/launch.yaml"])
        _, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(flows(out), ["TC-CAM-001-use-pose-opens-camera.yaml", "TC-EXT-001-consent-cancel.yaml",
                                      "TC-EXT-003-extract-flag-off.yaml"])

    def test_o3_deleted_flow_file_is_not_selected(self):
        self.fx.commit(deletes=[f"{FLOWS}/TC-SET-001-settings-about.yaml"])
        _, out = self.fx.run()
        self.assertEqual(flows(out), [])

    def test_l1_empty_diff_is_none(self):
        self.fx.commit(edits=["docs/readme.md"])
        proc, out = self.fx.run(base="HEAD")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")


def parse_map_lists(path):
    """Minimal reader for the map's list values (patterns), independent of the script under test."""
    with open(path) as fh:
        text = fh.read()
    patterns = {"source": [], "tests": [], "flows": [], "shared": [], "ignore": []}
    section = None
    for raw in text.splitlines():
        line = raw.split(" #")[0].rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        always = re.match(r"^always:\s*\[(.*)\]\s*$", line)
        if always:
            patterns["tests"] += [x.strip() for x in always.group(1).split(",") if x.strip()]
            continue
        top = re.match(r"^(shared|ignore):\s*$", line)
        if top:
            section = top.group(1)
            continue
        if re.match(r"^\S", line):
            section = None
            continue
        inline = re.match(r"^\s+(source|tests|flows):\s*\[(.*)\]\s*$", line)
        if inline:
            patterns[inline.group(1)] += [s.strip().strip("\"'") for s in inline.group(2).split(",") if s.strip()]
            continue
        item = re.match(r"^\s+-\s+(.*)$", line)
        if item and section:
            patterns[section].append(item.group(1).strip().strip("\"'"))
    return patterns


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


def tracked(prefix):
    res = subprocess.run(["git", "ls-files", prefix], cwd=REPO, capture_output=True, text=True, check=True)
    return [p for p in res.stdout.splitlines() if p]


class RealMapTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.path.exists(REAL_MAP):
            raise AssertionError("docs/qa/test-impact-map.yaml is missing")
        cls.p = parse_map_lists(REAL_MAP)
        cls.test_classes = sorted(
            os.path.basename(f)[:-6] for f in tracked("mobile/iosApp/iosAppTests") if f.endswith("Tests.swift"))
        cls.flow_files = [os.path.basename(f) for f in tracked("mobile/iosApp/maestro/flows")]
        cls.sources = tracked("mobile/iosApp/iosApp")

    def test_m1_every_tests_entry_resolves_to_a_real_class(self):
        self.assertTrue(self.p["tests"], "map lists no tests")
        for pat in self.p["tests"]:
            self.assertTrue([c for c in self.test_classes if fnmatch.fnmatchcase(c, pat)],
                            f"tests pattern '{pat}' matches no class in iosAppTests")

    def test_m2_every_flows_entry_resolves_to_a_real_flow(self):
        self.assertTrue(self.p["flows"], "map lists no flows")
        for pat in self.p["flows"]:
            self.assertTrue([f for f in self.flow_files if fnmatch.fnmatchcase(f[:-5], pat)],
                            f"flows pattern '{pat}' matches no file in maestro/flows")

    def test_m3_every_source_glob_matches_a_real_file(self):
        self.assertTrue(self.p["source"], "map lists no source globs")
        for pat in self.p["source"]:
            rx = glob_re(pat)
            self.assertTrue([s for s in self.sources if rx.match(s)], f"source glob '{pat}' matches no file")

    def test_m4_every_app_source_file_is_classified(self):
        rxs = [glob_re(p) for p in self.p["shared"] + self.p["ignore"] + self.p["source"]]
        gaps = [s for s in self.sources if not any(r.match(s) for r in rxs)]
        self.assertEqual(gaps, [], "app files that would be reported as unmapped")


class IosVerifyIntegrationTests(unittest.TestCase):
    def test_n1_bad_affected_base_fails_fast_before_any_build_or_simulator(self):
        # xcodebuild/xcrun/maestro are replaced by stubs that record a call and fail, so the test
        # proves the failure happens before any build or simulator work, not just that it fails.
        with tempfile.TemporaryDirectory() as stubs:
            marker = os.path.join(stubs, "called")
            for tool in ("xcodebuild", "xcrun", "maestro", "simctl"):
                path = os.path.join(stubs, tool)
                with open(path, "w") as fh:
                    fh.write(f"#!/bin/sh\necho {tool} >> '{marker}'\nexit 99\n")
                os.chmod(path, 0o755)
            env = {**os.environ, "IOS_VERIFY_AFFECTED_BASE": "no-such-ref-ap012",
                   "PATH": stubs + os.pathsep + os.environ["PATH"]}
            env.pop("IOS_VERIFY_ONLY_TESTING", None)
            proc = subprocess.run(["bash", IOS_VERIFY, "--check-env"], cwd=REPO, env=env,
                                  capture_output=True, text=True)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("no-such-ref-ap012", proc.stderr)
            self.assertFalse(os.path.exists(marker), "a build/simulator tool was invoked")


if __name__ == "__main__":
    unittest.main()
