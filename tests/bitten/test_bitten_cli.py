#!/usr/bin/env python3
"""Unit and integration tests for tools/bitten Proton-style launcher CLI."""
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BITTEN = ROOT / "tools" / "bitten"
HELLO_MACHO = ROOT / "build" / "tests" / "c" / "hello"


class TestBittenCLI(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="bitten-cli-test-"))
        self.env = os.environ.copy()
        self.env["BITTEN_HOME"] = str(self.tmp / "home")
        self.env.pop("BITTEN_DISPLAY", None)
        self.env.pop("BITTEN_DISPLAY_PORT", None)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _make_fake_app(self, name="Demo", bundle_id="com.example.demo", binary=None):
        app = self.tmp / f"{name}.app"
        macos = app / "Contents" / "MacOS"
        macos.mkdir(parents=True)
        exe = macos / name
        if binary and Path(binary).is_file():
            shutil.copy2(binary, exe)
        else:
            exe.write_bytes(b"\xcf\xfa\xed\xfe" + b"\x00" * 60)
            exe.chmod(0o755)
        with (app / "Contents" / "Info.plist").open("wb") as f:
            plistlib.dump({
                "CFBundleExecutable": name,
                "CFBundleIdentifier": bundle_id,
                "CFBundleName": name,
                "CFBundleShortVersionString": "1.2.3",
            }, f)
        return app

    def _run_cli(self, *args):
        return subprocess.run(
            [sys.executable, str(BITTEN), *args],
            env=self.env, capture_output=True, text=True, check=True,
        )

    def test_install_list_prefix_dry_run_and_uninstall(self):
        app = self._make_fake_app("SampleApp", "org.bitten.sample")
        out = self._run_cli("install", str(app)).stdout
        self.assertIn("Installed SampleApp", out)
        self.assertIn("org.bitten.sample", out)

        listed = self._run_cli("list").stdout
        self.assertIn("SampleApp", listed)
        self.assertIn("org.bitten.sample 1.2.3", listed)

        pfx = Path(self._run_cli("prefix", "SampleApp").stdout.strip())
        self.assertTrue((pfx / "Library" / "Preferences").is_dir())
        self.assertTrue((pfx / "Library" / "Application Support").is_dir())

        dry = json.loads(self._run_cli("run", "SampleApp", "--dry-run", "--", "--flag").stdout)
        self.assertEqual(dry["display"], "auto")
        self.assertEqual(dry["home"], str(pfx))
        self.assertEqual(dry["cmd"][-1], "--flag")
        self.assertTrue(dry["cmd"][1].endswith("/Applications/SampleApp.app/Contents/MacOS/SampleApp"))

        self._run_cli("uninstall", "SampleApp", "--purge")
        self.assertFalse(pfx.exists())
        self.assertIn("No apps installed.", self._run_cli("list").stdout)

    @unittest.skipUnless(HELLO_MACHO.is_file(), "build/tests/c/hello not built")
    def test_run_real_macho_app_bundle(self):
        app = self._make_fake_app("HelloApp", "org.bitten.hello", binary=HELLO_MACHO)
        res = self._run_cli("run", str(app))
        self.assertIn("hello", res.stdout.lower())


if __name__ == "__main__":
    unittest.main()
