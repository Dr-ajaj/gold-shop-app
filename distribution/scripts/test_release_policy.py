"""Tests of release_policy.py and update_manifests.py (required vs optional).

Run: python3 -m unittest discover -s distribution/scripts -p 'test_*.py'
(flutter test runs them too: test/features/settings/release_policy_test.dart).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

import release_policy as rp  # noqa: E402

PLATFORMS = ("android", "ios", "windows")


class OverrideParsing(unittest.TestCase):
    def test_values(self):
        for v in ("true", "True", "TRUE", " yes ", "1", True):
            self.assertIs(rp.parse_override(v), True, v)
        for v in ("false", "False", "no", "0", False):
            self.assertIs(rp.parse_override(v), False, v)
        for v in (None, "", "auto", "AUTO"):
            self.assertIsNone(rp.parse_override(v), v)
        with self.assertRaises(ValueError):
            rp.parse_override("maybe")


class PolicyFile(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.root, "shops", "s"))
        self.addCleanup(shutil.rmtree, self.root)

    def write(self, text):
        with open(os.path.join(self.root, "shops", "s", "release.json"), "w", encoding="utf-8") as f:
            f.write(text)

    def test_missing_file_means_required(self):
        self.assertTrue(rp.release_required("s", "auto", self.root))
        self.assertTrue(rp.release_required("nope", None, self.root))

    def test_file_values(self):
        self.write('{"required": false}')
        self.assertFalse(rp.release_required("s", "auto", self.root))
        self.write('{"required": true}')
        self.assertTrue(rp.release_required("s", "", self.root))
        for bad in ("{}", "not json", "[]", '{"required": "huh"}'):
            self.write(bad)
            self.assertTrue(rp.release_required("s", "auto", self.root), bad)

    def test_override_wins(self):
        self.write('{"required": true}')
        self.assertFalse(rp.release_required("s", "false", self.root))
        self.write('{"required": false}')
        self.assertTrue(rp.release_required("s", "true", self.root))

    def test_cli(self):
        self.write('{"required": false}')
        script = os.path.join(self.root, "distribution", "scripts")
        os.makedirs(script)
        shutil.copy(os.path.join(HERE, "release_policy.py"), script)
        run = lambda *o: subprocess.run([sys.executable, "-I", os.path.join(script, "release_policy.py"), "--shop", "s", *o], capture_output=True, text=True, check=True).stdout.strip()
        self.assertEqual(run(), "false")
        self.assertEqual(run("--override", "auto"), "false")
        self.assertEqual(run("--override", "true"), "true")
        self.assertNotEqual(subprocess.run([sys.executable, "-I", os.path.join(script, "release_policy.py"), "--shop", "s", "--override", "x"], capture_output=True).returncode, 0)

    def test_dar_dahab_coming_release_is_optional(self):
        with open(os.path.join(REPO, "shops", "dar_dahab", "release.json"), encoding="utf-8") as f:
            self.assertEqual(json.load(f), {"required": False})
        self.assertFalse(rp.release_required("dar_dahab", "auto", REPO))


class NextMinBuild(unittest.TestCase):
    def test_required_is_the_new_build(self):
        self.assertEqual(rp.next_min_build({"build": 13, "min_build": 11}, 14, True), 14)
        self.assertEqual(rp.next_min_build({}, 14, True), 14)

    def test_optional_keeps_previous(self):
        self.assertEqual(rp.next_min_build({"build": 15, "min_build": 14}, 16, False), 14)
        # Old manifest (no min_build): its build was required.
        self.assertEqual(rp.next_min_build({"build": 13}, 14, False), 13)
        # Per platform first, then top-level.
        prev = {"build": 15, "min_build": 14, "platforms": {"ios": {"build": 15, "min_build": 12}, "android": {"build": 15}}}
        self.assertEqual(rp.next_min_build(prev, 16, False, "ios"), 12)
        self.assertEqual(rp.next_min_build(prev, 16, False, "android"), 14)
        self.assertEqual(rp.next_min_build(prev, 16, False, "windows"), 14)
        # Nothing published before → the new build; never above it.
        self.assertEqual(rp.next_min_build({}, 14, False), 14)
        self.assertEqual(rp.next_min_build({"build": 20}, 14, False), 14)


class UpdateManifests(unittest.TestCase):
    """Runs update_manifests.py in a scratch copy of the repo layout."""

    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        scripts = os.path.join(self.root, "distribution", "scripts")
        os.makedirs(scripts)
        for f in ("update_manifests.py", "release_policy.py"):
            shutil.copy(os.path.join(HERE, f), scripts)
        os.makedirs(os.path.join(self.root, "shops", "s"))
        with open(os.path.join(self.root, "shops", "s", "shop.json"), "w", encoding="utf-8") as f:
            json.dump({"name_ar": "س", "name_en": "S"}, f)
        self.ddir = os.path.join(self.root, "distribution", "s")
        os.makedirs(self.ddir)
        # dar_dahab's manifest as published for v1.2.9 (build 13, no min_build);
        # a fixed copy, so later releases don't change these tests.
        shutil.copy(os.path.join(HERE, "fixtures", "latest_b13.json"), os.path.join(self.ddir, "latest.json"))
        with open(os.path.join(self.root, "pubspec.yaml"), "w") as f:
            f.write("version: 1.3.0+14\n")
        self.assets = os.path.join(self.root, "dist")
        os.makedirs(self.assets)

    def release(self, version, build, required=None, policy=None):
        for n in (f"s-{version}.apk", f"s-{version}.ipa", f"s-{version}-setup.exe"):
            with open(os.path.join(self.assets, n), "wb") as f:
                f.write(b"x" * 3)
        if policy is not None:
            with open(os.path.join(self.root, "shops", "s", "release.json"), "w") as f:
                json.dump({"required": policy}, f)
        cmd = [sys.executable, "-I", os.path.join(self.root, "distribution", "scripts", "update_manifests.py"),
               "--shop", "s", "--version", version, "--build", str(build), "--tag", f"s-v{version}-b{build}",
               "--repo", "o/r", "--assets", self.assets, "--site", "https://x.github.io"]
        if required is not None:
            cmd += ["--required", required]
        subprocess.run(cmd, check=True, capture_output=True, text=True)
        with open(os.path.join(self.ddir, "latest.json"), encoding="utf-8") as f:
            return json.load(f)

    def mins(self, m):
        return [m["min_build"]] + [m["platforms"][p]["min_build"] for p in PLATFORMS]

    def test_required_release(self):
        m = self.release("1.3.0", 14, required="true")
        self.assertEqual(m["build"], 14)
        self.assertEqual(self.mins(m), [14, 14, 14, 14])
        self.assertTrue(m["required"])
        self.assertEqual([m["platforms"][p]["build"] for p in PLATFORMS], [14, 14, 14])
        self.assertEqual(m["coming_soon"], ["تسجيل الدخول بحساب Google"])  # kept

    def test_optional_release_after_old_manifest_keeps_its_build(self):
        m = self.release("1.3.0", 14, required="false")
        self.assertEqual(m["build"], 14)
        self.assertEqual(self.mins(m), [13, 13, 13, 13])
        self.assertFalse(m["required"])

    def test_sequence_required_then_optional_then_required(self):
        self.assertEqual(self.mins(self.release("1.3.0", 14, required="true")), [14] * 4)
        m = self.release("1.3.1", 15, required="false")
        self.assertEqual((m["build"], self.mins(m)), (15, [14] * 4))
        m = self.release("1.3.2", 16, required="false")
        self.assertEqual((m["build"], self.mins(m)), (16, [14] * 4))
        m = self.release("1.4.0", 17, required="true")
        self.assertEqual((m["build"], self.mins(m)), (17, [17] * 4))

    def test_auto_reads_release_json_and_defaults_to_required(self):
        self.assertEqual(self.mins(self.release("1.3.0", 14)), [14] * 4)  # no release.json → required
        self.assertEqual(self.mins(self.release("1.3.1", 15, policy=False)), [14] * 4)
        self.assertEqual(self.mins(self.release("1.3.2", 16, required="auto", policy=True)), [16] * 4)
        # The explicit flag beats the file.
        self.assertEqual(self.mins(self.release("1.3.3", 17, required="false", policy=True)), [16] * 4)


if __name__ == "__main__":
    unittest.main()
