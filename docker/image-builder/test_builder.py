#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
"""Tests for the Oligarchy Docker image builder.

  python3 -m unittest discover -s docker/image-builder -v
"""

import base64
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import builder  # noqa: E402
import server  # noqa: E402

DOLLAR_BRACE = "$" + "{"


def ssh_key(kind="ssh-ed25519", comment="me@laptop"):
    k = kind.encode()
    blob = struct.pack(">I", len(k)) + k + b"\x00" * 32
    return f"{kind} {base64.b64encode(blob).decode()} {comment}".strip()


class ValidationTests(unittest.TestCase):
    def test_defaults(self):
        cfg = builder.validate({"schema": 1})
        self.assertEqual(cfg["profile"], "nixos-generic")
        self.assertEqual(cfg["hostname"], "oligarchy")
        self.assertEqual(cfg["username"], "user")
        self.assertEqual(cfg["timezone"], "America/Los_Angeles")
        self.assertEqual(cfg["keymap"], "us")
        self.assertEqual(cfg["demod"], {"enable": False, "engine": "local", "dspVm": False})

    def test_empty_object_gets_schema_default(self):
        self.assertEqual(builder.validate({})["schema"], 1)

    def test_example_config_is_valid(self):
        cfg = builder.load_config(os.path.join(HERE, "config", "image.example.json"))
        self.assertEqual(builder.public_config(cfg)["profile"], "nixos-generic")

    def test_hostname_lowercased(self):
        self.assertEqual(builder.validate({"hostname": "Studio"})["hostname"], "studio")

    def assertRejected(self, raw, needle=None):
        with self.assertRaises(builder.ConfigError) as cm:
            builder.validate(raw)
        if needle:
            self.assertIn(needle, str(cm.exception))

    def test_bad_schema(self):
        self.assertRejected({"schema": 2}, "schema")
        self.assertRejected({"schema": True}, "schema")
        self.assertRejected({"schema": "1"}, "schema")

    def test_unknown_keys(self):
        self.assertRejected({"password": "x"}, "unknown key")
        self.assertRejected({"demod": {"gpu": True}}, "unknown demod key")

    def test_not_an_object(self):
        self.assertRejected([], "JSON object")

    def test_profiles(self):
        for p in builder.PROFILES:
            self.assertEqual(builder.validate({"profile": p})["profile"], p)
        for p in ("plain", "builder", "nixos-asher", "", None, 3):
            self.assertRejected({"profile": p}, "profile")

    def test_injection_rejected(self):
        for bad in ['a"; rm -rf /', "a b", "-abc", "a" * 64, "$(id)", "host.name", "x" + DOLLAR_BRACE + "y}"]:
            self.assertRejected({"hostname": bad}, "hostname")
        for bad in ["Root", "1user", "a b", "u;id", "root", "nixos", "nixbld1", ""]:
            self.assertRejected({"username": bad}, "username")
        for bad in ["../../etc/passwd", "America/Los Angeles", "/UTC", "a;b"]:
            self.assertRejected({"timezone": bad}, "timezone")
        for bad in ["us; id", "US", "us$(x)"]:
            self.assertRejected({"keymap": bad}, "keymap")

    def test_extra_packages(self):
        cfg = builder.validate({"extraPackages": ["htop", "kdePackages.kate", "python3Packages.requests", "htop"]})
        self.assertEqual(cfg["extraPackages"], ["htop", "kdePackages.kate", "python3Packages.requests"])
        for bad in ["htop vim", "htop;id", "(pkgs.x)", "./x", "a..b", ".htop", "htop.", DOLLAR_BRACE + "pkgs}", '"x"', 5]:
            self.assertRejected({"extraPackages": [bad]}, "extraPackages")
        self.assertRejected({"extraPackages": "htop"}, "list")

    def test_ssh_keys(self):
        key = ssh_key()
        cfg = builder.validate({"sshAuthorizedKeys": [key, key, ""]})
        self.assertEqual(cfg["sshAuthorizedKeys"], [key])
        rsa = ssh_key("ssh-rsa", "")
        self.assertEqual(builder.validate({"sshAuthorizedKeys": [rsa]})["sshAuthorizedKeys"], [rsa])
        for bad in ["ssh-ed25519 AAAA", "not a key", 'ssh-ed25519 AAAA" ; id', ssh_key("ssh-rsa").replace("ssh-rsa", "ssh-ed25519", 1)]:
            self.assertRejected({"sshAuthorizedKeys": [bad]}, "SSH public key")
        self.assertRejected({"sshAuthorizedKeys": ["-----BEGIN OPENSSH PRIVATE KEY-----"]}, "PRIVATE")
        self.assertRejected({"sshAuthorizedKeys": key}, "list")

    def test_demod(self):
        self.assertRejected({"demod": {"engine": "vm"}}, "engine")
        self.assertRejected({"demod": {"enable": "yes"}}, "true or false")
        self.assertRejected({"demod": []}, "object")
        cfg = builder.validate({"demod": {"enable": True, "engine": "local"}})
        self.assertTrue(any("professional" in w for w in cfg["_warnings"]))
        cfg = builder.validate({"demod": {"enable": True, "engine": "remote", "dspVm": True}})
        self.assertEqual(cfg["_warnings"], [])

    def test_local_nix(self):
        self.assertIsNone(builder.validate({"localNix": "   "})["localNix"])
        self.assertRejected({"localNix": 5}, "localNix")
        self.assertRejected({"localNix": "x" * (builder.MAX_LOCAL_NIX + 1)}, "KiB")

    def test_bad_json_file(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "image.json")
            with open(p, "w") as f:
                f.write("{nope")
            with self.assertRaises(builder.ConfigError):
                builder.load_config(p)
            with self.assertRaises(builder.ConfigError):
                builder.load_config(os.path.join(d, "missing.json"))


class GenerationTests(unittest.TestCase):
    def gen(self, raw):
        return builder.generate_local_nix(builder.validate(raw))

    def test_generic_default(self):
        nix = self.gen({})
        self.assertTrue(nix.startswith(builder.SEED_MARKER))
        self.assertIn('networking.hostName = lib.mkOverride 40 "oligarchy";', nix)
        self.assertIn('custom.user.name = lib.mkOverride 40 "user";', nix)
        self.assertNotIn("custom.demod", nix)
        self.assertNotIn("custom.vm.dsp", nix)
        self.assertNotIn("sshAuthorizedKeys", nix)
        self.assertNotIn("imports =", nix)

    def test_framework_profile_name(self):
        cfg = builder.validate({"profile": "nixos", "hostname": "fw16"})
        self.assertEqual(builder.image_name(cfg), "oligarchy-nixos-fw16")

    def test_demod_local(self):
        nix = self.gen({"demod": {"enable": True}})
        self.assertIn("enable = lib.mkOverride 40 true;", nix)
        self.assertIn('engine = lib.mkOverride 40 "local";', nix)
        self.assertNotIn("custom.vm.dsp", nix)

    def test_demod_remote_dsp_vm(self):
        nix = self.gen({"demod": {"enable": True, "engine": "remote", "dspVm": True}})
        self.assertIn('engine = lib.mkOverride 40 "remote";', nix)
        self.assertIn("custom.vm.dsp.enable = lib.mkOverride 40 true;", nix)
        self.assertIn("professional", nix)

    def test_ssh_keys_beat_installer_mkforce(self):
        key = ssh_key()
        nix = self.gen({"sshAuthorizedKeys": [key]})
        self.assertIn(f'custom.user.sshAuthorizedKeys = lib.mkOverride 40 [ "{key}" ];', nix)

    def test_extra_packages(self):
        nix = self.gen({"extraPackages": ["htop", "kdePackages.kate"]})
        self.assertIn('(lib.getAttrFromPath (lib.splitString "." "htop") pkgs)', nix)
        self.assertIn('(lib.getAttrFromPath (lib.splitString "." "kdePackages.kate") pkgs)', nix)

    def test_local_nix_import(self):
        self.assertIn("imports = [ ./local-extra.nix ];", self.gen({"localNix": "{ ... }: { }"}))

    def test_nix_string_escaping(self):
        self.assertEqual(builder._nix_str("a" + DOLLAR_BRACE + "b}"), '"a\\' + DOLLAR_BRACE + 'b}"')

    def test_default_profile_rewrite(self):
        text = 'a\n        defaultProfile = "nixos-generic";\n  defaultProfile = "nixos-generic";\n'
        new, n = builder.set_default_profile(text, "nixos-fw13")
        self.assertEqual(n, 2)
        self.assertNotIn("nixos-generic", new)
        with self.assertRaises(RuntimeError):
            builder.set_default_profile("nothing", "nixos")

    def test_prepare_source(self):
        with tempfile.TemporaryDirectory() as d:
            repo = os.path.join(d, "repo")
            os.makedirs(os.path.join(repo, "installer"))
            with open(os.path.join(repo, "flake.nix"), "w") as f:
                f.write('{\n  defaultProfile = "nixos-generic";\n}\n')
            cfg = builder.validate({"profile": "nixos-intel", "localNix": "{ ... }: { }"})
            dest = os.path.join(d, "src")
            builder.prepare_source(cfg, repo, dest)
            with open(os.path.join(dest, "hosts/installed/local.nix")) as f:
                self.assertTrue(f.read().startswith(builder.SEED_MARKER))
            self.assertTrue(os.path.isfile(os.path.join(dest, "hosts/installed/local-extra.nix")))
            with open(os.path.join(dest, "flake.nix")) as f:
                self.assertIn('defaultProfile = "nixos-intel";', f.read())
            with open(os.path.join(repo, "flake.nix")) as f:
                self.assertIn('defaultProfile = "nixos-generic";', f.read())
            # a second run over the same scratch dir replaces its own seed
            builder.prepare_source(builder.validate({}), repo, dest)
            self.assertFalse(os.path.exists(os.path.join(dest, "hosts/installed/local-extra.nix")))

    def test_prepare_refuses_foreign_local_nix(self):
        with tempfile.TemporaryDirectory() as d:
            repo = os.path.join(d, "repo")
            os.makedirs(os.path.join(repo, "hosts/installed"))
            with open(os.path.join(repo, "flake.nix"), "w") as f:
                f.write("{}")
            with open(os.path.join(repo, "hosts/installed/local.nix"), "w") as f:
                f.write("{ }")
            with self.assertRaises(RuntimeError):
                builder.prepare_source(builder.validate({}), repo, os.path.join(d, "src"))

    def test_preview_command(self):
        pv = builder.preview(builder.validate({"hostname": "box"}))
        self.assertEqual(pv["output"], "oligarchy-nixos-generic-box.iso")
        self.assertIn("nix build", pv["command"])
        self.assertIn("#iso", pv["command"])


class PreflightTests(unittest.TestCase):
    def run_preflight(self, *args, env=None):
        e = dict(os.environ)
        e.update(env or {})
        return subprocess.run(["bash", os.path.join(HERE, "preflight.sh"), *args],
                              capture_output=True, text=True, env=e)

    def test_json(self):
        p = self.run_preflight("--json", env={"OLIGARCHY_REPO": os.path.dirname(os.path.dirname(HERE))})
        data = json.loads(p.stdout)
        self.assertIn(data["status"], ("ok", "warn", "error"))
        ids = [c["id"] for c in data["checks"]]
        for want in ("arch", "memory", "disk_nix", "disk_out", "nix", "repo"):
            self.assertIn(want, ids)
        for c in data["checks"]:
            self.assertIn(c["status"], ("ok", "warn", "error"))
            self.assertTrue(c["message"])
        repo = [c for c in data["checks"] if c["id"] == "repo"][0]
        self.assertEqual(repo["status"], "ok")

    def test_missing_repo_warns(self):
        data = json.loads(self.run_preflight("--json", env={"OLIGARCHY_REPO": "/nonexistent-repo"}).stdout)
        repo = [c for c in data["checks"] if c["id"] == "repo"][0]
        self.assertEqual(repo["status"], "warn")
        self.assertIn("github.com/ALH477/Oligarchy", repo["message"])

    def test_thresholds_warn(self):
        data = json.loads(self.run_preflight("--json", env={"OLIGARCHY_MIN_RAM_GIB": "100000",
                                                            "OLIGARCHY_MIN_DISK_GIB": "100000"}).stdout)
        st = {c["id"]: c["status"] for c in data["checks"]}
        self.assertEqual(st["memory"], "warn")
        self.assertEqual(st["disk_nix"], "warn")
        self.assertEqual(data["status"], "warn")

    def test_human(self):
        p = self.run_preflight()
        self.assertIn("Oligarchy image builder preflight", p.stdout)
        self.assertIn("overall:", p.stdout)


class HttpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp()
        cls.saved = (builder.OUT_DIR, builder.CONFIG_DIR, builder.REPO_DIR)
        builder.OUT_DIR = os.path.join(cls.tmp, "out")
        builder.CONFIG_DIR = os.path.join(cls.tmp, "config")
        builder.REPO_DIR = os.path.dirname(os.path.dirname(HERE))
        os.makedirs(builder.OUT_DIR)
        cls.srv = server.make_server("127.0.0.1", 0)
        cls.port = cls.srv.server_address[1]
        cls.thread = threading.Thread(target=cls.srv.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()
        builder.OUT_DIR, builder.CONFIG_DIR, builder.REPO_DIR = cls.saved
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def req(self, path, body=None, headers=None):
        url = f"http://127.0.0.1:{self.port}{path}"
        data = None if body is None else json.dumps(body).encode()
        r = urllib.request.Request(url, data=data, method="POST" if body is not None else "GET")
        if data is not None:
            r.add_header("Content-Type", "application/json")
        for k, v in (headers or {}).items():
            r.add_header(k, v)
        try:
            with urllib.request.urlopen(r, timeout=30) as resp:
                return resp.status, resp.read(), resp.headers.get("Content-Type")
        except urllib.error.HTTPError as e:
            return e.code, e.read(), e.headers.get("Content-Type")

    def test_health(self):
        s, b, _ = self.req("/api/health")
        self.assertEqual(s, 200)
        self.assertTrue(json.loads(b)["ok"])

    def test_index(self):
        s, b, ct = self.req("/")
        self.assertEqual(s, 200)
        self.assertIn("text/html", ct)
        self.assertIn(b"Oligarchy", b)

    def test_preflight(self):
        s, b, _ = self.req("/api/preflight")
        self.assertEqual(s, 200)
        data = json.loads(b)
        self.assertIn("checks", data)
        self.assertEqual(data["source"]["kind"], "local")

    def test_preview(self):
        s, b, _ = self.req("/api/preview", {"schema": 1, "demod": {"enable": True, "engine": "remote", "dspVm": True}})
        self.assertEqual(s, 200)
        data = json.loads(b)
        self.assertIn("custom.vm.dsp.enable = lib.mkOverride 40 true;", data["localNix"])
        s, b, _ = self.req("/api/preview", {"hostname": "bad host"})
        self.assertEqual(s, 400)
        self.assertTrue(json.loads(b)["errors"])

    def test_outputs(self):
        with open(os.path.join(builder.OUT_DIR, "oligarchy-nixos-generic-test.iso"), "wb") as f:
            f.write(b"iso")
        with open(os.path.join(builder.OUT_DIR, "oligarchy-nixos-generic-test.iso.sha256"), "w") as f:
            f.write("abc  oligarchy-nixos-generic-test.iso\n")
        s, b, _ = self.req("/api/outputs")
        self.assertEqual(s, 200)
        outs = json.loads(b)["outputs"]
        self.assertEqual(outs[0]["name"], "oligarchy-nixos-generic-test.iso")
        self.assertEqual(outs[0]["sha256"], "abc")
        s, b, _ = self.req("/download/oligarchy-nixos-generic-test.iso")
        self.assertEqual((s, b), (200, b"iso"))
        for bad in ("/download/..%2F..%2Fetc%2Fpasswd", "/download/builder.py", "/download/.hidden.iso"):
            self.assertEqual(self.req(bad)[0], 404)

    def test_foreign_host_rejected(self):
        self.assertEqual(self.req("/api/health", headers={"Host": "evil.example"})[0], 403)
        self.assertEqual(self.req("/api/preview", {"schema": 1}, headers={"Origin": "http://evil.example"})[0], 403)

    def test_not_found(self):
        self.assertEqual(self.req("/api/nope")[0], 404)

    def test_status_and_cancel_idle(self):
        s, b, _ = self.req("/api/status")
        self.assertIn(json.loads(b)["state"], ("idle", "succeeded", "failed", "cancelled"))
        s, b, _ = self.req("/api/cancel", {})
        self.assertEqual(s, 200)


if __name__ == "__main__":
    unittest.main()
