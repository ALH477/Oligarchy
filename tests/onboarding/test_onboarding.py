#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
"""Unit tests for oligarchy-new-host and oligarchy-doctor. No root or NixOS needed."""

import contextlib
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
SCRIPT = Path(os.environ.get("OLIGARCHY_ONBOARDING_SCRIPT", ROOT / "installer" / "onboarding.py"))
FIXTURE = Path(os.environ.get(
    "OLIGARCHY_HARDWARE_FIXTURE",
    ROOT / "tests" / "fixtures" / "installed" / "generic-no-platform" / "hardware-configuration.nix",
))

spec = importlib.util.spec_from_file_location("oligarchy_onboarding", SCRIPT)
ob = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ob)

PLATFORM = {
    "schema": 1,
    "cpu": "intel",
    "gpu": "nvidia-optimus",
    "hasDgpu": True,
    "dgpuPciId": None,
    "rocmGfxOverride": None,
    "igpuVendor": "intel",
    "prime": {"igpuBusId": "PCI:0:2:0", "nvidiaBusId": "PCI:1:0:0"},
    "formFactor": "laptop",
    "battery": True,
    "touchpad": True,
    "framework": False,
    "frameworkModel": None,
}


class OnboardingTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)
        self.repo = self.base / "Oligarchy"
        (self.repo / "installer").mkdir(parents=True)
        (self.repo / "hosts").mkdir()
        (self.repo / "flake.nix").write_text("{ }\n")
        (self.repo / "flake.lock").write_text("{ }\n")
        (self.repo / "installer" / "installed.nix").write_text("{ }\n")
        self.host = self.repo / "hosts" / "installed"
        self.hardware = self.base / "hardware.nix"
        self.hardware.write_text(FIXTURE.read_text())
        self.payload = dict(PLATFORM)

        detector = mock.Mock()
        detector.detect_platform.side_effect = lambda: (dict(self.payload), "vendor", "product")
        self.patches = [
            mock.patch.object(ob, "load_detector", return_value=detector),
            mock.patch.object(ob.platform, "machine", return_value="x86_64"),
        ]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in reversed(self.patches):
            p.stop()
        self.tmp.cleanup()

    def run_cmd(self, fn, *args):
        out, err = io.StringIO(), io.StringIO()
        argv = ["--flake", str(self.repo), *args]
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            with mock.patch.object(sys, "argv", ["oligarchy-onboarding", fn, *argv]):
                rc = ob.main()
        return rc, out.getvalue() + err.getvalue()

    def create(self, *args):
        return self.run_cmd(
            "new-host", "--user", "maria", "--hostname", "werkbank",
            "--timezone", "Europe/Berlin", "--firmware", "efi",
            "--hardware-config", str(self.hardware), *args,
        )

    def snapshot(self):
        return {
            p.relative_to(self.repo).as_posix(): p.read_bytes()
            for p in self.repo.rglob("*") if p.is_file() and ".git" not in p.parts
        }

    def test_creates_personal_host(self):
        rc, out = self.create(
            "--full-name", "Maria Example", "--email", "maria@example.com",
            "--locale", "de_DE.utf8", "--keyboard", "de:nodeadkeys",
        )
        self.assertEqual(rc, 0, out)
        data = json.loads((self.host / "install.json").read_text())
        self.assertEqual(data["schema"], 1)
        self.assertEqual(data["profile"], "nixos-generic")
        self.assertEqual(data["hostname"], "werkbank")
        self.assertEqual(data["timeZone"], "Europe/Berlin")
        self.assertEqual(data["user"], {"name": "maria", "fullName": "Maria Example", "autologin": False})
        self.assertEqual(data["locale"], {"LANG": "de_DE.UTF-8"})
        self.assertEqual(data["keyboard"]["layout"], "de")
        self.assertEqual(data["keyboard"]["variant"], "nodeadkeys")
        self.assertEqual(json.loads((self.host / "platform.json").read_text()), PLATFORM)
        local = (self.host / "local.nix").read_text()
        self.assertIn('custom.user.email = "maria@example.com";', local)
        for text in [json.dumps(data), local]:
            self.assertNotIn("asher", text.lower())
            self.assertNotIn("demodllc", text.lower())
        self.assertIn("#installed", out)

    def test_dry_run_writes_nothing(self):
        before = self.snapshot()
        rc, out = self.create("--dry-run")
        self.assertEqual(rc, 0, out)
        self.assertIn("Dry run", out)
        self.assertEqual(before, self.snapshot())
        self.assertFalse(self.host.exists())

    def test_never_overwrites(self):
        self.assertEqual(self.create()[0], 0)
        (self.host / "local.nix").write_text("# mine\n")
        before = self.snapshot()
        rc, out = self.create()
        self.assertEqual(rc, 1)
        self.assertIn("already exists", out)
        rc, out = self.run_cmd("new-host", "--init-local")
        self.assertEqual(rc, 1)
        self.assertEqual(before, self.snapshot())

    def test_refuses_dangling_symlink(self):
        self.host.symlink_to(self.base / "missing")
        rc, _ = self.create()
        self.assertEqual(rc, 1)
        self.assertTrue(self.host.is_symlink())

    def test_atomic_rename_refuses_existing_empty_directory(self):
        src = self.base / "src"
        dst = self.base / "dst"
        src.mkdir()
        dst.mkdir()
        with self.assertRaises(ob.Error):
            ob.rename_noreplace(src, dst)
        self.assertTrue(src.exists())

    def test_invalid_input_writes_nothing(self):
        cases = [
            ["--user", "root"],
            ["--user", "Bad User"],
            ["--user", "nixbld1"],
            ["--hostname=-bad"],
            ["--hostname", "a" * 64],
            ["--timezone", "../../etc/passwd"],
            ["--timezone", "Mars/Olympus"],
            ["--email", "not-an-email"],
            ["--locale", "C"],
            ["--keyboard", "de;rm"],
            ["--full-name", "line\nbreak"],
        ]
        for case in cases:
            with self.subTest(case=case):
                rc, out = self.create(*case)
                self.assertEqual(rc, 1, out)
                self.assertFalse(self.host.exists())

    def test_bios_requires_disk(self):
        rc, out = self.create("--firmware", "bios")
        self.assertEqual(rc, 1, out)
        rc, out = self.create("--firmware", "bios", "--boot-device", "/dev/sda")
        self.assertEqual(rc, 0, out)
        boot = json.loads((self.host / "install.json").read_text())["boot"]
        self.assertEqual(boot["firmware"], "bios")
        self.assertEqual(boot["device"], "/dev/sda")

    def test_profile_selection(self):
        self.payload["frameworkModel"] = "13"
        self.assertEqual(ob.suggested_profile(self.payload), "nixos-fw13")
        self.payload["frameworkModel"] = "16"
        self.assertEqual(ob.suggested_profile(self.payload), "nixos")
        with mock.patch.object(ob.platform, "machine", return_value="aarch64"):
            rc, out = self.create()
        self.assertEqual(rc, 0, out)
        self.assertEqual(json.loads((self.host / "install.json").read_text())["profile"], "nixos-asahi")
        self.assertFalse((self.host / "platform.json").exists())

    def test_runs_hardware_generator(self):
        bindir = self.base / "bin"
        bindir.mkdir()
        gen = bindir / "nixos-generate-config"
        log = self.base / "args"
        gen.write_text(
            "#!/bin/sh\n"
            f'echo "$@" > "{log}"\n'
            f'cat "{self.hardware}"\n'
        )
        gen.chmod(0o755)
        with mock.patch.dict(os.environ, {"PATH": f"{bindir}:{os.environ['PATH']}"}):
            rc, out = self.run_cmd("new-host", "--user", "maria", "--firmware", "efi")
        self.assertEqual(rc, 0, out)
        self.assertEqual(log.read_text().strip(), "--show-hardware-config")

        gen.write_text("#!/bin/sh\necho scan failed >&2\nexit 1\n")
        shutil.rmtree(self.host)
        with mock.patch.dict(os.environ, {"PATH": f"{bindir}:{os.environ['PATH']}"}):
            rc, out = self.run_cmd("new-host", "--user", "maria", "--firmware", "efi")
        self.assertEqual(rc, 1)
        self.assertIn("scan failed", out)
        self.assertFalse(self.host.exists())

    def test_rejects_placeholder_hardware(self):
        self.hardware.write_text('{ fileSystems."/".device = "/dev/disk/by-uuid/FILL-IN-ROOT-UUID"; }\n')
        rc, out = self.create()
        self.assertEqual(rc, 1)
        self.assertIn("FILL-IN", out)

    def test_interactive(self):
        answers = iter(["sam", "sam-pc", "UTC", "Sam Example", ""])
        with mock.patch("builtins.input", side_effect=lambda _: next(answers)):
            rc, out = self.run_cmd(
                "new-host", "--interactive", "--firmware", "efi",
                "--hardware-config", str(self.hardware),
            )
        self.assertEqual(rc, 0, out)
        data = json.loads((self.host / "install.json").read_text())
        self.assertEqual(data["user"]["name"], "sam")
        self.assertEqual(data["hostname"], "sam-pc")
        self.assertIn("# custom.user.email", (self.host / "local.nix").read_text())

    def test_init_local_for_iso_install(self):
        rc, _ = self.run_cmd("new-host", "--init-local")
        self.assertEqual(rc, 1)
        self.assertEqual(self.create()[0], 0)
        (self.host / "local.nix").unlink()
        rc, out = self.run_cmd("new-host", "--init-local")
        self.assertEqual(rc, 0, out)
        self.assertTrue((self.host / "local.nix").is_file())

    def test_nix_string_escaping(self):
        value = 'a"' + '$' + '{b}' + '\\' + 'c'
        expected = '"a' + '\\' + '"' + '\\' + '$' + '{b}' + '\\\\' + 'c"'
        self.assertEqual(ob.nix_str(value), expected)

    def test_doctor(self):
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 1)
        self.assertIn("hosts/installed does not exist", out)

        self.assertEqual(self.create("--email", "maria@example.com")[0], 0)
        before = self.snapshot()
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 0, out)
        self.assertEqual(before, self.snapshot())

        (self.host / "platform.json").write_text('{"schema": 2}')
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 1)
        self.assertIn("unsupported schema", out)

        (self.host / "install.json").write_text("not json")
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 1)
        self.assertIn("cannot read", out)

    @unittest.skipUnless(shutil.which("git"), "git not available")
    def test_doctor_detects_untracked_files(self):
        self.assertEqual(self.create()[0], 0)
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 1)
        self.assertIn("Git does not track", out)
        subprocess.run(["git", "-C", str(self.repo), "add", "hosts/installed"], check=True)
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 0, out)

    @unittest.skipUnless(shutil.which("nix-instantiate"), "nix-instantiate not available")
    def test_doctor_detects_nix_syntax_error(self):
        self.assertEqual(self.create()[0], 0)
        (self.host / "local.nix").write_text("{ broken = ; }\n")
        rc, out = self.run_cmd("doctor")
        self.assertEqual(rc, 1)
        self.assertIn("local.nix does not parse", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
