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
MAESTRO = "mobile/iosApp/maestro"
FLOWS = MAESTRO + "/flows"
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
  - scripts/affected-tests.sh
  - scripts/tests/**
script_tests: [scripts/affected-tests.sh, scripts/tests/**]
server:
  root: {SERVER}
always: [ArchitectureTests]
full_only: [PerfTests]
areas:
  jobs:
    source: [{APP}/Features/Jobs/**]
    tests: [Jobs*, JobDetailLatencyTests]
    flows: [TC-EXT-*]
  camera:
    source: [{APP}/Features/Camera/**]
    tests: [CameraFeatureTests]
    flows: [TC-CAM-*]
  poses:
    source: [{APP}/Features/Poses/**]
    tests: [PoseTests]
    flows: [TC-BRW-*]
  account:
    source: [{APP}/Features/Support/SignIn.swift]
    tests: [SignInTests]
    flows: [TC-ACC-*]
"""

XC = "import XCTest\n"
PBXPROJ = "mobile/iosApp/iosApp.xcodeproj/project.pbxproj"
PBX_BASE = (
    "/* Begin PBXBuildFile section */\n"
    "\t\tAA01 /* JobsScreen.swift in Sources */ = {isa = PBXBuildFile; fileRef = BB01 /* JobsScreen.swift */; };\n"
    "/* End PBXBuildFile section */\n"
    "/* Begin PBXFileReference section */\n"
    '\t\tBB01 /* JobsScreen.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = JobsScreen.swift; sourceTree = "<group>"; };\n'
    "/* End PBXFileReference section */\n"
    "/* Begin PBXGroup section */\n"
    "\t\t\t\tBB01 /* JobsScreen.swift */,\n"
    "/* End PBXGroup section */\n"
    "/* Begin PBXSourcesBuildPhase section */\n"
    "\t\t\t\tAA01 /* JobsScreen.swift in Sources */,\n"
    "/* End PBXSourcesBuildPhase section */\n"
    "\t\t\t\tSWIFT_VERSION = 5.0;\n"
    "\t\t\tbuildPhases = (\n"
    "\t\t\t\tPH01 /* Sources */,\n"
    "\t\t\t\tPH02 /* RevenueCat key provenance */,\n"
    "\t\t\t);\n"
)


def pbx_lines(name, uid):
    return [
        f"\t\t{uid}A /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {uid}B /* {name} */; }};\n",
        f'\t\t{uid}B /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};\n',
        f"\t\t\t\t{uid}B /* {name} */,\n",
        f"\t\t\t\t{uid}A /* {name} in Sources */,\n",
    ]
FIXTURE_FILES = {
    f"{APP}/Core/Network/APIClient.swift": "struct APIClientCore {}\n",
    f"{APP}/Features/AppFeatureRoot.swift": "struct AppFeatureRoot {}\n",
    f"{APP}/Features/Jobs/JobsScreen.swift": "struct JobsScreen {}\n",
    f"{APP}/Features/Jobs/Job Row View.swift": "struct JobRowView {}\n",
    f"{APP}/Features/Camera/CameraFeature.swift": "struct CameraFeature { let a = PoseFilterState() }\n",
    f"{APP}/Features/Poses/PoseServiceAdapter.swift": "final class PoseFilterState {}\n",
    f"{APP}/Features/Support/SignIn.swift": "struct SignInView {}\n",
    f"{TESTS}/Features/JobsScreenModelTests.swift":
        XC + "final class JobsScreenModelTests: XCTestCase {}\nfinal class JobsScreenSnapshotTests: XCTestCase {}\n",
    f"{TESTS}/Features/JobsServiceTests.swift": XC + "final class JobsServiceTests: XCTestCase { let f = JobsFixtures() }\n",
    f"{TESTS}/Features/JobDetailLatencyTests.swift": XC + "final class JobDetailLatencyTests: XCTestCase {}\n",
    f"{TESTS}/Features/JobsFixtures.swift": "struct JobsFixtures {}\n",
    f"{TESTS}/Features/CameraFeatureTests.swift":
        XC + "final class CameraFeatureTests: XCTestCase { let p = ViewProbe() }\nfinal class CameraTimerTests: XCTestCase {}\n",
    f"{TESTS}/Features/FeatureStateTests.swift": XC + "final class FeatureStateTests: XCTestCase { let a = PoseFilterState() }\n",
    f"{TESTS}/Features/PoseTests.swift": XC + "final class PoseCatalogTests: XCTestCase {}\n",
    f"{TESTS}/Features/SignInTests.swift":
        XC + "class EmailSignInTests: XCTestCase {}\nfinal class AuthErrorCopyTests: XCTestCase {}\n"
        "final class SubSignInTests: EmailSignInTests {}\n",
    f"{TESTS}/Architecture/ArchitectureTests.swift": XC + "final class SessionArchTests: XCTestCase {}\n",
    f"{TESTS}/Helpers/ViewProbe.swift": "struct ViewProbe {}\n",
    f"{TESTS}/Helpers/NoTypes.swift": "extension String {}\n",
    f"{FLOWS}/TC-EXT-001-consent-cancel.yaml": "tags: [TC-EXT-001, p0, e2e]\n",
    f"{FLOWS}/TC-EXT-003-extract-flag-off.yaml": "tags: [TC-EXT-003, p0]\n",
    f"{FLOWS}/TC-EXT-005-add-pose-form-validation.yaml": "tags: [TC-EXT-005, p1]\n",
    f"{FLOWS}/TC-CAM-001-use-pose-opens-camera.yaml": "tags: [TC-CAM-001, p0]\n",
    f"{FLOWS}/TC-BRW-001-launch-catalogue.yaml": "tags: [TC-BRW-001, p1]\n",
    f"{FLOWS}/TC-SET-001-settings-about.yaml": "tags: [TC-SET-001, p1]\n---\n- runFlow: ../subflows/launch.yaml\n",
    f"{FLOWS}/TC-ACC-001-account-signed-out.yaml": "tags: [TC-ACC-001, p1]\n---\n- runFlow:\n    file: ../subflows/outer.yaml\n",
    f"{MAESTRO}/subflows/launch.yaml": "- launchApp\n",
    f"{MAESTRO}/subflows/outer.yaml": "- runFlow: inner.yaml\n",
    f"{MAESTRO}/subflows/inner.yaml": "- tapOn: x\n",
    f"{MAESTRO}/subflows/unused.yaml": "- tapOn: y\n",
    f"{MAESTRO}/run.sh": "#!/bin/sh\n",
    f"{SERVER}/src/routes/x.ts": "a",
    f"{SERVER}/package.json": "{}",
    "docs/readme.md": "a",
    "plans/p.md": "a",
    "scripts/ios-verify.sh": "a",
    "scripts/affected-tests.sh": "a",
    "mobile/iosApp/iosApp.xcodeproj/project.pbxproj": PBX_BASE,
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
            target = os.path.join(self.root, rel)
            old = open(target).read() if os.path.exists(target) else ""
            write(self.root, rel, old + "\n// edit\n")
        for rel in deletes:
            git(self.root, "rm", "-q", rel)
        for old, new in moves:
            os.makedirs(os.path.dirname(os.path.join(self.root, new)), exist_ok=True)
            git(self.root, "mv", old, new)
        git(self.root, "add", "-A")
        git(self.root, "commit", "-q", "-m", "change")

    def diverge(self, main_edits, branch_edits):
        """Branch `feat` edits one set of files; `main` moves on with another set after the fork."""
        git(self.root, "checkout", "-q", "-b", "feat")
        self.commit(edits=branch_edits)
        git(self.root, "checkout", "-q", "main")
        self.commit(edits=main_edits)
        git(self.root, "checkout", "-q", "feat")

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


JOBS = ["JobDetailLatencyTests", "JobsScreenModelTests", "JobsScreenSnapshotTests", "JobsServiceTests"]
ARCH = ["SessionArchTests"]
CAMERA = ["CameraFeatureTests", "CameraTimerTests"]
P0 = ["TC-CAM-001-use-pose-opens-camera.yaml", "TC-EXT-001-consent-cancel.yaml", "TC-EXT-003-extract-flag-off.yaml"]


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.fx = Fixture()
        self.addCleanup(self.fx.close)

    def test_a1_feature_source_selects_every_class_of_its_area_plus_always(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        proc, out = self.fx.run()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(classes(out), sorted(JOBS + ARCH))
        self.assertEqual(flows(out), ["TC-EXT-001-consent-cancel.yaml", "TC-EXT-003-extract-flag-off.yaml",
                                      "TC-EXT-005-add-pose-form-validation.yaml"])

    def test_b1_core_is_full_with_all_p0_flows(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift"])
        proc, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.assertNotIn("unmapped", proc.stderr)
        self.assertEqual(flows(out), P0)

    def test_b2_pbxproj_is_full(self):
        self.fx.commit(edits=["mobile/iosApp/iosApp.xcodeproj/project.pbxproj"])
        proc, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.assertNotIn("unmapped", proc.stderr)

    def test_b3_root_view_and_verify_script_are_full_without_unmapped_warning(self):
        for path in (f"{APP}/Features/AppFeatureRoot.swift", "scripts/ios-verify.sh"):
            self.fx.commit(edits=[path])
            proc, out = self.fx.run()
            self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL", path)
            self.assertNotIn("unmapped", proc.stderr, path)

    def test_b4_shared_absorbs_area(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift", f"{APP}/Features/Jobs/JobsScreen.swift"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_c1_changed_test_file_selects_the_class_it_declares(self):
        self.fx.commit(edits=[f"{TESTS}/Features/JobDetailLatencyTests.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["JobDetailLatencyTests"])
        self.assertEqual(flows(out), [])

    def test_c2_helper_with_types_selects_the_tests_that_reference_them(self):
        self.fx.commit(edits=[f"{TESTS}/Features/JobsFixtures.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["JobsServiceTests"])

    def test_c3_file_whose_name_matches_no_declared_class_selects_declared_classes(self):
        self.fx.commit(edits=[f"{TESTS}/Features/SignInTests.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), ["AuthErrorCopyTests", "EmailSignInTests", "SubSignInTests"])
        self.assertNotIn("SignInTests", classes(out))

    def test_c4_file_with_several_classes_selects_all_of_them(self):
        self.fx.commit(edits=[f"{TESTS}/Features/CameraFeatureTests.swift"])
        self.assertEqual(classes(self.fx.run()[1]), CAMERA)

    def test_c5_area_selection_covers_classes_in_files_named_by_the_map(self):
        self.fx.commit(edits=[f"{APP}/Features/Support/SignIn.swift"])
        self.assertEqual(classes(self.fx.run()[1]),
                         sorted(["AuthErrorCopyTests", "EmailSignInTests", "SubSignInTests"] + ARCH))

    def test_c6_class_subclassing_a_declared_test_class_is_still_a_test_class(self):
        self.fx.commit(edits=[f"{TESTS}/Features/SignInTests.swift"])
        self.assertIn("SubSignInTests", classes(self.fx.run()[1]))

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
        self.assertEqual(out["SCRIPT_TESTS"], "")

    def test_e2_ignored_paths_do_not_widen_selection(self):
        self.fx.commit(edits=["docs/readme.md", f"{APP}/Features/Camera/CameraFeature.swift"])
        _, out = self.fx.run()
        self.assertEqual(classes(out), sorted(CAMERA + ARCH))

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

    def test_g1_pre_merge_runs_the_full_unit_suite_and_every_p0_flow(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        _, plain = self.fx.run()
        _, merge = self.fx.run("--pre-merge")
        self.assertNotIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(plain))
        self.assertEqual(merge["IOS_VERIFY_ONLY_TESTING"], "FULL")
        self.assertIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(merge))
        self.assertIn("TC-EXT-005-add-pose-form-validation.yaml", flows(merge))
        self.assertNotIn("TC-SET-001-settings-about.yaml", flows(merge))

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
        self.assertIn("JobsServiceTests", classes(self.fx.run()[1]))

    def test_i3_deleted_test_file_is_not_selected(self):
        self.fx.commit(deletes=[f"{TESTS}/Features/JobDetailLatencyTests.swift"],
                       edits=[f"{TESTS}/Features/CameraFeatureTests.swift"])
        self.assertEqual(classes(self.fx.run()[1]), CAMERA)

    def test_i4_rename_across_areas_selects_both(self):
        self.fx.commit(moves=[(f"{APP}/Features/Jobs/JobsScreen.swift", f"{APP}/Features/Camera/JobsScreen.swift")])
        _, out = self.fx.run()
        self.assertIn("JobsServiceTests", classes(out))
        self.assertIn("CameraFeatureTests", classes(out))

    def test_j_worktree_flag_controls_uncommitted_changes(self):
        self.fx.commit(edits=["docs/readme.md"])
        write(self.fx.root, f"{APP}/Features/Jobs/JobsScreen.swift", "struct JobsScreen { var dirty = 1 }\n")
        write(self.fx.root, f"{APP}/Features/Camera/NewFile.swift", "struct NewThing {}\n")
        _, committed = self.fx.run()
        _, dirty = self.fx.run("--worktree")
        self.assertEqual(committed["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertIn("JobsServiceTests", classes(dirty))
        self.assertIn("CameraFeatureTests", classes(dirty))

    def test_k1_json_output(self):
        self.fx.commit(edits=[f"{SERVER}/src/routes/x.ts", f"{APP}/Features/Camera/CameraFeature.swift"])
        proc, _ = self.fx.run("--json")
        data = json.loads(proc.stdout)
        self.assertEqual(data["IOS_VERIFY_ONLY_TESTING"], ",".join(sorted(CAMERA + ARCH)))
        self.assertIn("npx vitest related", data["SERVER_CMD"])
        self.assertIn("MAESTRO_FLOWS", data)
        self.assertIn("SCRIPT_TESTS", data)

    def test_l1_empty_diff_is_none(self):
        self.fx.commit(edits=["docs/readme.md"])
        proc, out = self.fx.run(base="HEAD")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")

    # --- code that other areas and tests reference ----------------------------------------
    def test_p1_provider_change_selects_referencing_tests_and_their_areas(self):
        self.fx.commit(edits=[f"{APP}/Features/Poses/PoseServiceAdapter.swift"])
        _, out = self.fx.run()
        self.assertIn("FeatureStateTests", classes(out))      # in no area, found by type reference
        self.assertIn("CameraFeatureTests", classes(out))     # camera source uses PoseFilterState
        self.assertIn("PoseCatalogTests", classes(out))       # the file's own area
        self.assertNotIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(out))
        self.assertNotIn("JobsServiceTests", classes(out))

    def test_p2_test_helper_with_types_selects_tests_using_it(self):
        self.fx.commit(edits=[f"{TESTS}/Helpers/ViewProbe.swift"])
        self.assertEqual(classes(self.fx.run()[1]), CAMERA)

    def test_p3_helper_without_declared_types_is_full(self):
        self.fx.commit(edits=[f"{TESTS}/Helpers/NoTypes.swift"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_q1_merge_base_ignores_what_main_did_after_the_fork(self):
        self.fx.diverge(main_edits=[f"{APP}/Features/Camera/CameraFeature.swift"],
                        branch_edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        _, out = self.fx.run(base="main")
        self.assertEqual(classes(out), sorted(JOBS + ARCH))

    # --- files whose dependents cannot be found by name ------------------------------------
    def test_t1_source_without_an_eligible_type_is_full(self):
        for rel, body in (("Jobs/FreeFuncs.swift", "func helper() {}\n"),
                          ("Jobs/Tiny.swift", "struct Abc {}\n"),
                          ("Jobs/Globals.swift", "let jobsLimit = 3\n")):
            write(self.fx.root, f"{APP}/Features/{rel}", body)
            self.fx.commit()
            self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL", rel)

    def test_t2_extension_only_file_is_full(self):
        write(self.fx.root, f"{APP}/Features/Poses/PoseExtOnly.swift", "extension PoseFilterState {}\n")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_t3_extension_of_a_type_declared_elsewhere_counts_as_changing_that_type(self):
        write(self.fx.root, f"{APP}/Features/Jobs/JobsExt.swift",
              "struct JobsExtThing {}\nextension PoseFilterState {}\n")
        self.fx.commit()
        _, out = self.fx.run()
        self.assertIn("FeatureStateTests", classes(out))      # references PoseFilterState, in no area
        self.assertIn("CameraFeatureTests", classes(out))     # camera source references PoseFilterState
        self.assertIn("JobsServiceTests", classes(out))       # the file's own area

    def test_t4_deleted_source_keeps_the_types_it_declared_at_the_merge_base(self):
        self.fx.commit(deletes=[f"{APP}/Features/Poses/PoseServiceAdapter.swift"])
        _, out = self.fx.run()
        self.assertIn("FeatureStateTests", classes(out))
        self.assertIn("CameraFeatureTests", classes(out))

    def test_t5_renamed_type_selects_users_of_the_old_name(self):
        write(self.fx.root, f"{APP}/Features/Poses/PoseServiceAdapter.swift", "final class PoseFilterStateV2 {}\n")
        self.fx.commit()
        self.assertIn("FeatureStateTests", classes(self.fx.run()[1]))

    def test_t6_types_in_comments_and_strings_are_not_declarations(self):
        write(self.fx.root, f"{APP}/Features/Jobs/Commented.swift",
              "// final class PoseFilterState {}\nstruct CommentedThing {}\n")
        self.fx.commit()
        self.assertNotIn("FeatureStateTests", classes(self.fx.run()[1]))

    # --- review round 2: FULL keeps affected flows; names that are not types ---------------
    def test_u1_full_keeps_a_changed_non_p0_flow_with_and_without_pre_merge(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift", f"{FLOWS}/TC-ACC-001-account-signed-out.yaml"])
        for extra in ((), ("--pre-merge",)):
            _, out = self.fx.run(*extra)
            self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL")
            self.assertIn("TC-ACC-001-account-signed-out.yaml", flows(out), extra)
            self.assertIn("TC-CAM-001-use-pose-opens-camera.yaml", flows(out), extra)

    def test_u2_full_keeps_flows_reached_through_a_changed_subflow_and_area_flows(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift", f"{MAESTRO}/subflows/launch.yaml",
                              f"{APP}/Features/Jobs/JobsScreen.swift"])
        _, out = self.fx.run()
        self.assertIn("TC-SET-001-settings-about.yaml", flows(out))
        self.assertIn("TC-EXT-005-add-pose-form-validation.yaml", flows(out))

    def _holder(self, body):
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift", body)
        write(self.fx.root, f"{TESTS}/Camera/RouteUserTests.swift",
              XC + "final class RouteUserTests: XCTestCase { func t() { reviewRoute(); _ = Zq(); _ = URL(string: \"x\")?.reviewFlag } }\n")
        self.fx.commit()

    def test_v1_top_level_function_names_are_followed(self):
        self._holder("struct ReviewHolder {}\nfunc reviewRoute() {}\n")
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift", "struct ReviewHolder {}\nfunc reviewRoute() { print(1) }\n")
        self.fx.commit()
        self.assertIn("RouteUserTests", classes(self.fx.run()[1]))

    def test_v1b_top_level_let_and_var_names_are_followed(self):
        self._holder("struct ReviewHolder {}\nlet reviewRoute = 1\n")
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift", "struct ReviewHolder {}\nlet reviewRoute = 2\n")
        self.fx.commit()
        self.assertIn("RouteUserTests", classes(self.fx.run()[1]))

    def test_v2_a_type_name_under_four_characters_is_full(self):
        self._holder("struct ReviewHolder {}\nstruct Zq {}\n")
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift", "struct ReviewHolder {}\nstruct Zq { var a = 1 }\n")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_v3_extension_of_a_type_outside_the_repo_is_full(self):
        self._holder("struct ReviewHolder {}\nextension URL { var reviewFlag: Int { 1 } }\n")
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift",
              "struct ReviewHolder {}\nextension URL { var reviewFlag: Int { 2 } }\n")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_v4_extension_of_a_type_declared_in_the_repo_is_not_full(self):
        write(self.fx.root, f"{APP}/Features/Jobs/JobsExt.swift", "struct JobsExtThing {}\nextension PoseFilterState {}\n")
        self.fx.commit()
        self.assertNotEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_v5_private_extension_of_an_outside_type_is_file_scoped_and_not_full(self):
        self._holder("struct ReviewHolder {}\nprivate extension URL { var reviewFlag: Int { 1 } }\n")
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift",
              "struct ReviewHolder {}\nprivate extension URL { var reviewFlag: Int { 2 } }\n")
        self.fx.commit()
        self.assertNotEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    # --- project.pbxproj: file bookkeeping only -------------------------------------------
    def _pbx_add(self, name, uid="CC01"):
        with open(os.path.join(self.fx.root, PBXPROJ), "a") as fh:
            fh.writelines(pbx_lines(name, uid))

    def test_w1_pbxproj_that_only_adds_a_swift_file_selects_that_file_not_full(self):
        write(self.fx.root, f"{APP}/Features/Jobs/NewThing.swift", "struct NewJobThing {}\n")
        self._pbx_add("NewThing.swift")
        self.fx.commit()
        proc, out = self.fx.run()
        self.assertEqual(classes(out), sorted(JOBS + ARCH))
        self.assertNotIn("unmapped", proc.stderr)

    def test_w2_pbxproj_ref_change_for_an_existing_file_selects_that_file(self):
        self._pbx_add("Job Row View.swift", "DD01")
        self.fx.commit()
        self.assertEqual(classes(self.fx.run()[1]), sorted(JOBS + ARCH))

    def test_w3_pbxproj_removing_a_file_reference_is_not_full(self):
        path = os.path.join(self.fx.root, PBXPROJ)
        text = open(path).read().replace("\t\tAA01 /* JobsScreen.swift in Sources */ = {isa = PBXBuildFile; fileRef = BB01 /* JobsScreen.swift */; };\n", "")
        write(self.fx.root, PBXPROJ, text)
        self.fx.commit(deletes=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        self.assertNotEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_w4_pbxproj_build_setting_change_is_full(self):
        path = os.path.join(self.fx.root, PBXPROJ)
        write(self.fx.root, PBXPROJ, open(path).read().replace("SWIFT_VERSION = 5.0;", "SWIFT_VERSION = 6.0;"))
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_w5_pbxproj_non_swift_resource_or_unrecognised_line_is_full(self):
        with open(os.path.join(self.fx.root, PBXPROJ), "a") as fh:
            fh.write("\t\tEE01 /* Logo.png in Resources */ = {isa = PBXBuildFile; fileRef = EE02 /* Logo.png */; };\n")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_w6_pbxproj_together_with_a_shared_file_is_still_full(self):
        write(self.fx.root, f"{APP}/Features/Jobs/NewThing.swift", "struct NewJobThing {}\n")
        self._pbx_add("NewThing.swift")
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift"])
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    # --- project.pbxproj: reordering and ghost registrations -------------------------------
    def _swap_phases(self):
        path = os.path.join(self.fx.root, PBXPROJ)
        text = open(path).read()
        one, two = "\t\t\t\tPH01 /* Sources */,\n", "\t\t\t\tPH02 /* RevenueCat key provenance */,\n"
        write(self.fx.root, PBXPROJ, text.replace(one + two, two + one))

    def test_y1_pbxproj_that_only_reorders_build_phases_is_full_even_pre_merge(self):
        self._swap_phases()
        self.fx.commit()
        for extra in ((), ("--pre-merge",)):
            self.assertEqual(self.fx.run(*extra)[1]["IOS_VERIFY_ONLY_TESTING"], "FULL", extra)

    def test_y2_file_registration_plus_a_reorder_in_one_diff_is_full(self):
        write(self.fx.root, f"{APP}/Features/Jobs/NewThing.swift", "struct NewJobThing {}\n")
        self._swap_phases()
        self._pbx_add("NewThing.swift")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    # Guards for behaviour that was already right (green on arrival).
    def test_y3_registering_a_file_that_is_not_in_the_repo_is_full(self):
        self._pbx_add("Ghost.swift")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_y4_uncommitted_pbxproj_build_setting_change_is_full_with_worktree(self):
        self.fx.commit(edits=[f"{APP}/Features/Jobs/JobsScreen.swift"])
        path = os.path.join(self.fx.root, PBXPROJ)
        write(self.fx.root, PBXPROJ, open(path).read().replace("SWIFT_VERSION = 5.0;", "SWIFT_VERSION = 6.0;"))
        self.assertEqual(self.fx.run("--worktree", base="HEAD")[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    def test_y5_extension_of_a_short_type_declared_in_the_repo_is_full(self):
        write(self.fx.root, f"{APP}/Features/Poses/Short.swift", "struct Zq {}\n")
        self.fx.commit()
        write(self.fx.root, f"{APP}/Features/Poses/Holder.swift", "struct ReviewHolder {}\nextension Zq {}\n")
        self.fx.commit()
        self.assertEqual(self.fx.run()[1]["IOS_VERIFY_ONLY_TESTING"], "FULL")

    # --- flows follow the changed file's area and runFlow, not type references --------------
    def test_x1_type_reference_selects_unit_tests_but_not_the_referencing_areas_flows(self):
        self.fx.commit(edits=[f"{APP}/Features/Poses/PoseServiceAdapter.swift"])
        _, out = self.fx.run()
        self.assertIn("CameraFeatureTests", classes(out))
        self.assertEqual(flows(out), ["TC-BRW-001-launch-catalogue.yaml"])

    # --- maestro ---------------------------------------------------------------------------
    def test_o1_changed_flow_file_selects_that_flow_only(self):
        self.fx.commit(edits=[f"{FLOWS}/TC-CAM-001-use-pose-opens-camera.yaml"])
        _, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(flows(out), ["TC-CAM-001-use-pose-opens-camera.yaml"])

    def test_o2_changed_subflow_selects_flows_that_run_it_plus_p0(self):
        self.fx.commit(edits=[f"{MAESTRO}/subflows/launch.yaml"])
        _, out = self.fx.run()
        self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "NONE")
        self.assertEqual(flows(out), sorted(P0 + ["TC-SET-001-settings-about.yaml"]))

    def test_o3_deleted_flow_file_is_not_selected(self):
        self.fx.commit(deletes=[f"{FLOWS}/TC-SET-001-settings-about.yaml"])
        self.assertEqual(flows(self.fx.run()[1]), [])

    def test_o4_nested_subflow_change_reaches_the_flow_through_the_outer_subflow(self):
        self.fx.commit(edits=[f"{MAESTRO}/subflows/inner.yaml"])
        self.assertIn("TC-ACC-001-account-signed-out.yaml", flows(self.fx.run()[1]))

    def test_o5_runner_or_unused_subflow_selects_only_p0(self):
        for path in (f"{MAESTRO}/run.sh", f"{MAESTRO}/subflows/unused.yaml"):
            self.fx.commit(edits=[path])
            self.assertEqual(flows(self.fx.run()[1]), P0, path)

    # --- the script's own tests ------------------------------------------------------------
    def test_s1_changing_the_selector_or_its_tests_prints_the_command_to_run_them(self):
        self.fx.commit(edits=["scripts/affected-tests.sh"])
        _, out = self.fx.run()
        self.assertEqual(out["SCRIPT_TESTS"], "python3 -I -m unittest discover -s scripts/tests")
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
        always = re.match(r"^(?:always|full_only):\s*\[(.*)\]\s*$", line)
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


XCTEST_DECL = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:public|internal|final|open)\s+)*class\s+(\w+)\s*:\s*([^{]+)\{", re.M)


def declared_test_classes(text):
    """Independent reader: classes inheriting XCTestCase directly or through another declared class."""
    decls = {m.group(1): [x.strip() for x in m.group(2).split(",")] for m in XCTEST_DECL.finditer(text)}
    found = {n for n, bases in decls.items() if "XCTestCase" in bases}
    grew = True
    while grew:
        grew = False
        for n, bases in decls.items():
            if n not in found and any(b in found for b in bases):
                found.add(n)
                grew = True
    return found


class RealMapTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.path.exists(REAL_MAP):
            raise AssertionError("docs/qa/test-impact-map.yaml is missing")
        cls.p = parse_map_lists(REAL_MAP)
        cls.test_files = [f for f in tracked("mobile/iosApp/iosAppTests") if f.endswith(".swift")]
        cls.flow_files = [os.path.basename(f) for f in tracked("mobile/iosApp/maestro/flows")]
        cls.sources = tracked("mobile/iosApp/iosApp")

    def test_m1_every_tests_entry_matches_a_real_test_file(self):
        self.assertTrue(self.p["tests"], "map lists no tests")
        names = [os.path.basename(f)[:-6] for f in self.test_files]
        for pat in self.p["tests"]:
            self.assertTrue([n for n in names if fnmatch.fnmatchcase(n, pat)],
                            f"tests pattern '{pat}' matches no file in iosAppTests")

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

    def test_m5_every_xctestcase_class_is_selectable_by_an_area_always_or_full_only(self):
        uncovered = {}
        for f in self.test_files:
            with open(os.path.join(REPO, f)) as fh:
                declared = declared_test_classes(fh.read())
            name = os.path.basename(f)[:-6]
            if declared and not any(fnmatch.fnmatchcase(name, pat) for pat in self.p["tests"]):
                uncovered[f] = sorted(declared)
        self.assertEqual(uncovered, {}, "test files whose classes no area, `always` or `full_only` entry selects")


class RealMapGoldenTests(unittest.TestCase):
    """Runs the real script with the real map in a shared clone of this repo's HEAD layout."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.root = os.path.join(cls.tmp.name, "clone")
        subprocess.run(["git", "clone", "-q", "--shared", REPO, cls.root], check=True, capture_output=True)
        git(cls.root, "config", "user.email", "t@example.com")
        git(cls.root, "config", "user.name", "t")
        git(cls.root, "checkout", "-q", "-b", "golden-base")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def select(self, *paths):
        git(self.root, "checkout", "-q", "--detach", "golden-base")
        for rel in paths:
            with open(os.path.join(self.root, rel), "a") as fh:
                fh.write("\n// golden edit\n")
        git(self.root, "commit", "-q", "-am", "edit")
        proc = subprocess.run(["bash", SCRIPT, "golden-base", "--map", REAL_MAP], cwd=self.root,
                              capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        out = dict(line.partition("=")[::2] for line in proc.stdout.splitlines() if "=" in line)
        return proc, out

    def test_r1_shared_areas_are_full_without_an_unmapped_warning(self):
        for rel in ("mobile/iosApp/iosApp/Core/DesignSystem/APDesignTokens.swift",
                    "mobile/iosApp/iosApp/Core/Network/AppConfig.swift",
                    "mobile/iosApp/iosApp/Core/Database/AppDatabase.swift",
                    "mobile/iosApp/iosApp/Features/AppFeatureRoot.swift",
                    "mobile/iosApp/iosApp.xcodeproj/project.pbxproj",
                    "mobile/iosApp/project.yml",
                    "mobile/iosApp/iosApp/Info.plist",
                    "scripts/ios-verify.sh"):
            proc, out = self.select(rel)
            self.assertEqual(out["IOS_VERIFY_ONLY_TESTING"], "FULL", rel)
            self.assertNotIn("unmapped", proc.stderr, rel)

    def test_r2_jobs_source_selects_jobs_tests_and_flows_not_camera_or_settings(self):
        _, out = self.select("mobile/iosApp/iosApp/Features/Jobs/AddPoseConsentSheet.swift")
        selected = out["IOS_VERIFY_ONLY_TESTING"].split(",")
        self.assertIn("JobDetailLatencyTests", selected)
        self.assertIn("SessionScopedArchitectureTests", selected)
        self.assertNotIn("CameraTimerTests", selected)
        names = [os.path.basename(p) for p in out["MAESTRO_FLOWS"].split()]
        self.assertTrue(any(n.startswith("TC-EXT-001") for n in names))
        self.assertFalse(any(n.startswith("TC-SET-") for n in names))

    def test_r3_pose_service_adapter_reaches_tests_outside_its_area(self):
        _, out = self.select("mobile/iosApp/iosApp/Features/Poses/PoseServiceAdapter.swift")
        selected = out["IOS_VERIFY_ONLY_TESTING"].split(",")
        for cls in ("FeatureStateTests", "LegacyDatabaseCompatibilityTests", "CameraPickerServerSearchTests"):
            self.assertIn(cls, selected)

    def test_r4_premium_gate_reaches_camera_and_account(self):
        _, out = self.select("mobile/iosApp/iosApp/Features/Support/PremiumGate.swift")
        selected = out["IOS_VERIFY_ONLY_TESTING"].split(",")
        self.assertIn("CameraFeatureTests", selected)
        names = [os.path.basename(p) for p in out["MAESTRO_FLOWS"].split()]
        self.assertTrue(any(n.startswith("TC-PAY-") for n in names))
        self.assertFalse(any(n.startswith("TC-CAM-") for n in names), "flows must not follow type references")

    def test_r6_top_level_function_is_followed_on_the_real_tree(self):
        _, out = self.select("mobile/iosApp/iosApp/Features/Poses/PosesFeature.swift")
        selected = out["IOS_VERIFY_ONLY_TESTING"].split(",")
        self.assertIn("CameraLastPoseTests", selected)
        self.assertIn("FeatureStateTests", selected)

    def test_r5_shared_test_helper_reaches_every_test_using_it(self):
        _, out = self.select("mobile/iosApp/iosAppTests/DesignSystem/APViewProbe.swift")
        selected = out["IOS_VERIFY_ONLY_TESTING"].split(",")
        for cls in ("CameraRatioViewportTests", "GalleryFeatureTests", "FeatureStateTests", "PaywallScreenLayoutTests"):
            self.assertIn(cls, selected)


def make_stubs(directory):
    marker = os.path.join(directory, "called")
    for tool in ("xcodebuild", "xcrun", "maestro", "simctl"):
        path = os.path.join(directory, tool)
        with open(path, "w") as fh:
            fh.write(f"#!/bin/sh\necho {tool} >> '{marker}'\nexit 99\n")
        os.chmod(path, 0o755)
    return marker


class IosVerifyIntegrationTests(unittest.TestCase):
    """ios-verify.sh runs from a fixture repo that holds copies of the real scripts; build tools are stubs."""

    def setUp(self):
        self.fx = Fixture()
        self.addCleanup(self.fx.close)
        for rel in ("scripts/ios-verify.sh", "scripts/affected-tests.sh"):
            with open(os.path.join(REPO, rel)) as src:
                write(self.fx.root, rel, src.read())
            os.chmod(os.path.join(self.fx.root, rel), 0o755)
        write(self.fx.root, "docs/qa/test-impact-map.yaml", FIXTURE_MAP)
        git(self.fx.root, "add", "-A")
        git(self.fx.root, "commit", "-q", "-m", "scripts")
        self.stubs = tempfile.TemporaryDirectory()
        self.addCleanup(self.stubs.cleanup)
        self.marker = make_stubs(self.stubs.name)

    def verify(self, *args, base=None, only=None):
        env = {**os.environ, "PATH": self.stubs.name + os.pathsep + os.environ["PATH"]}
        env.pop("IOS_VERIFY_AFFECTED_BASE", None)
        env.pop("IOS_VERIFY_ONLY_TESTING", None)
        if base:
            env["IOS_VERIFY_AFFECTED_BASE"] = base
        if only:
            env["IOS_VERIFY_ONLY_TESTING"] = only
        return subprocess.run(["bash", os.path.join(self.fx.root, "scripts/ios-verify.sh"), *args],
                              cwd=self.fx.root, env=env, capture_output=True, text=True)

    def test_n1_bad_affected_base_fails_fast_before_any_build_or_simulator(self):
        proc = self.verify("--check-env", base="no-such-ref-ap012")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("no-such-ref-ap012", proc.stderr)
        self.assertFalse(os.path.exists(self.marker), "a build/simulator tool was invoked")

    def test_n2_nothing_affected_exits_ok_without_touching_any_build_tool(self):
        proc = self.verify(base="HEAD")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("NONE", proc.stdout)
        self.assertFalse(os.path.exists(self.marker), "NONE must stop before any slot/build/simulator work")

    def test_n3_uncommitted_edits_count_as_affected(self):
        write(self.fx.root, f"{APP}/Features/Jobs/JobsScreen.swift", "struct JobsScreen { var dirty = 1 }\n")
        proc = self.verify("--check-env", base="HEAD")
        self.assertIn("affected (base HEAD): " + ",".join(sorted(JOBS + ARCH)), proc.stdout)
        self.assertNotIn("NONE", proc.stdout)
        self.assertFalse(os.path.exists(self.marker))

    def test_n4_the_class_list_becomes_only_testing_selectors(self):
        self.fx.commit(edits=[f"{TESTS}/Features/JobDetailLatencyTests.swift"])
        proc = self.verify("--check-env", base="HEAD~1")
        self.assertIn("selection: -only-testing:iosAppTests/JobDetailLatencyTests", proc.stdout)

    def test_n5_full_keeps_the_full_run(self):
        self.fx.commit(edits=[f"{APP}/Core/Network/APIClient.swift"])
        proc = self.verify("--check-env", base="HEAD~1")
        self.assertIn("affected (base HEAD~1): FULL", proc.stdout)
        self.assertNotIn("selection:", proc.stdout)

    def test_n6_unset_variable_and_explicit_selection_leave_behaviour_alone(self):
        write(self.fx.root, f"{APP}/Features/Jobs/JobsScreen.swift", "struct JobsScreen { var dirty = 1 }\n")
        plain = self.verify("--check-env")
        self.assertNotIn("affected", plain.stdout)
        self.assertNotIn("selection:", plain.stdout)
        explicit = self.verify("--check-env", base="HEAD", only="CameraTimerTests")
        self.assertIn("selection: -only-testing:iosAppTests/CameraTimerTests", explicit.stdout)
        self.assertNotIn("affected", explicit.stdout)


if __name__ == "__main__":
    unittest.main()
