#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
"""Create and check a personal Oligarchy host configuration.

  oligarchy-new-host   write hosts/installed/ for an existing NixOS machine or
                       a mounted target, or create local.nix after an ISO install
  oligarchy-doctor     read-only checks before nixos-rebuild

Neither command partitions disks, installs a system, or changes the git index.
"""

from __future__ import annotations

import argparse
import ctypes
import importlib.util
import json
import os
import platform
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent

HEADER = (
    "# SPDX-" + "FileCopyrightText: 2026 DeMoD LLC\n"
    "# SPDX-" + "License-Identifier: BSD-3-Clause\n"
)
PROFILES = ["nixos-generic", "nixos", "nixos-fw13", "nixos-intel", "nixos-optimus", "nixos-asahi"]
USERNAME_RE = re.compile(r"[a-z_][a-z0-9_-]{0,31}")
HOSTNAME_RE = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
TIMEZONE_RE = re.compile(r"[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+-]+){0,2}")
LOCALE_RE = re.compile(r"([a-z]{2,3}_[A-Z]{2})(?:\.(?:UTF-8|UTF8|utf8|utf-8))?", re.IGNORECASE)
KEYBOARD_RE = re.compile(r"([a-z0-9_,-]+)(?::([a-z0-9_,-]*))?")
EMAIL_RE = re.compile(r"[^\s@<>\"']+@[^\s@<>\"']+\.[^\s@<>\"']+")
RESERVED = {"root", "nixos", "nobody"}


class Error(Exception):
    pass


def nix_str(value: str) -> str:
    return json.dumps(value, ensure_ascii=False).replace("${", "\\${")


def exists(path: Path) -> bool:
    return os.path.lexists(path)


def is_oligarchy(path: Path) -> bool:
    return (path / "flake.nix").is_file() and (path / "installer" / "installed.nix").is_file()


def find_flake(arg: str | None) -> Path:
    if arg is not None:
        path = Path(arg).expanduser().resolve()
    else:
        cwd = Path.cwd().resolve()
        path = next((p for p in [cwd, *cwd.parents] if is_oligarchy(p)), Path("/etc/nixos"))
    if not is_oligarchy(path):
        raise Error(f"{path} is not an Oligarchy flake; pass --flake /path/to/Oligarchy")
    return path


def load_detector():
    spec = importlib.util.spec_from_file_location("oligarchy_hw_detect", HERE / "hw-detect.py")
    if spec is None or spec.loader is None:
        raise Error("cannot load hw-detect.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def current_timezone(root: Path = Path("/")) -> str:
    link = root / "etc" / "localtime"
    try:
        target = os.readlink(link)
        if "zoneinfo/" in target:
            tz = target.split("zoneinfo/", 1)[1]
            if TIMEZONE_RE.fullmatch(tz):
                return tz
    except OSError:
        pass
    try:
        tz = (root / "etc" / "timezone").read_text(encoding="utf-8").strip()
        if TIMEZONE_RE.fullmatch(tz):
            return tz
    except OSError:
        pass
    return "UTC"


def current_locale(root: Path = Path("/")) -> str | None:
    try:
        text = (root / "etc" / "locale.conf").read_text(encoding="utf-8")
    except OSError:
        return None
    for line in text.splitlines():
        if line.startswith("LANG="):
            value = line.split("=", 1)[1].strip().strip("\"'")
            m = LOCALE_RE.fullmatch(value)
            if m:
                lang, region = m.group(1).split("_")
                return f"{lang.lower()}_{region.upper()}.UTF-8"
    return None


def zone_dirs() -> list[Path]:
    candidates = [
        os.environ.get("OLIGARCHY_ZONEINFO", ""),
        "/etc/zoneinfo",
        "/usr/share/zoneinfo",
        "/run/current-system/sw/share/zoneinfo",
    ]
    return [Path(p) for p in candidates if p and Path(p).is_dir()]


def validate_timezone(tz: str) -> None:
    if not TIMEZONE_RE.fullmatch(tz):
        raise Error(f"invalid time zone {tz!r}; use an IANA name such as Europe/Berlin or UTC")
    dirs = zone_dirs()
    if dirs:
        if not any((d / tz).is_file() for d in dirs):
            raise Error(f"unknown time zone {tz!r}; list valid names with: timedatectl list-timezones")
        return
    try:
        from zoneinfo import ZoneInfo, available_timezones
        if available_timezones():
            ZoneInfo(tz)
    except Exception as exc:
        raise Error(f"unknown time zone {tz!r}") from exc


def normalize_locale(value: str) -> str:
    m = LOCALE_RE.fullmatch(value)
    if not m:
        raise Error(f"invalid locale {value!r}; use a UTF-8 locale such as de_DE.UTF-8")
    lang, region = m.group(1).split("_")
    return f"{lang.lower()}_{region.upper()}.UTF-8"


def check_text(label: str, value: str) -> None:
    if any(ord(c) < 32 or ord(c) == 127 for c in value):
        raise Error(f"{label} must not contain control characters")


def local_template(email: str | None = None) -> str:
    email_line = (
        f"  custom.user.email = {nix_str(email)};"
        if email
        else '  # custom.user.email = "you@example.com";'
    )
    return (
        HEADER
        + """#
# Personal settings for this machine. These override the installer's answers
# and the detected hardware. Uncomment only what you want to change.
# Check with oligarchy-doctor, then rebuild the same flake with #installed.
{ pkgs, ... }:
{
"""
        + email_line
        + """
  # networking.hostName = "my-computer";
  # custom.user.fullName = "Your Name";
  # custom.locale.timeZone = "Europe/Berlin";

  # Change both when switching language:
  # custom.locale.language = "de-DE";
  # custom.locale.glibcLocale = "de_DE.UTF-8";
  # custom.locale.keyboard.layout = "de";
  # custom.locale.keyboard.variant = "";

  # amd, intel, nvidia, nvidia-optimus, amd-nvidia, auto (or apple on Asahi)
  # custom.platform.gpu = "auto";

  # Public keys only. Never put a private key here.
  # custom.user.sshAuthorizedKeys = [ "ssh-ed25519 AAAA... you@example.com" ];

  # custom.demod.enable = true;
  # custom.screensaver.enable = true;

  # IP blocklists need feed pins; see docs/onboarding.md before enabling.
  # networking.firewall.blocklists.enable = true;

  # environment.systemPackages = with pkgs; [ htop ];
}
"""
    )


def git(repo: Path, *args: str) -> subprocess.CompletedProcess | None:
    exe = shutil.which("git")
    if not exe:
        return None
    env = dict(os.environ)
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["LC_ALL"] = "C"
    try:
        return subprocess.run(
            [exe, "-c", f"safe.directory={repo}", "-C", str(repo), *args],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
    except OSError:
        return None


def git_root(repo: Path) -> bool:
    """True when this flake itself is a git checkout (Nix then sees tracked files only)."""
    return exists(repo / ".git")


def next_steps(repo: Path) -> None:
    q = shlex.quote(str(repo))
    print()
    print("Next steps:")
    print(f"  Review {q}/hosts/installed/ and edit local.nix for personal settings.")
    if git_root(repo):
        sudo = "sudo " if os.geteuid() == 0 and repo == Path("/etc/nixos") else ""
        print(f"  {sudo}git -C {q} add hosts/installed")
    print(f"  oligarchy-doctor --flake {q}")
    print(f"  sudo nixos-rebuild dry-build --flake {q}#installed")
    print(f"  sudo nixos-rebuild switch --flake {q}#installed")


def restore_owner(repo: Path, paths: list[Path]) -> None:
    """When sudo writes into a user's own clone, leave the new files to that user."""
    if os.geteuid() != 0:
        return
    uid = os.environ.get("SUDO_UID", "")
    gid = os.environ.get("SUDO_GID", "")
    if not (uid.isdigit() and gid.isdigit()):
        return
    if repo.stat().st_uid != int(uid):
        return
    for p in paths:
        os.chown(p, int(uid), int(gid), follow_symlinks=False)


def rename_noreplace(src: Path, dst: Path) -> None:
    libc = ctypes.CDLL(None, use_errno=True)
    fn = getattr(libc, "renameat2", None)
    if fn is None:
        raise Error("this system does not support atomic no-overwrite directory creation")
    fn.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    fn.restype = ctypes.c_int
    # AT_FDCWD = -100, RENAME_NOREPLACE = 1 (Linux).
    if fn(-100, os.fsencode(src), -100, os.fsencode(dst), 1) != 0:
        err = ctypes.get_errno()
        if err in (17, 39):
            raise Error(f"{dst} already exists; nothing was overwritten")
        raise OSError(err, os.strerror(err), str(dst))


def ask(label: str, default: str | None = None) -> str:
    suffix = f" [{default}]" if default else ""
    while True:
        try:
            value = input(f"{label}{suffix}: ").strip()
        except EOFError as exc:
            raise Error("input ended; nothing was written") from exc
        if value:
            return value
        if default is not None:
            return default
        print("A value is required.")


def suggested_profile(payload: dict | None) -> str:
    if platform.machine().lower() in ("aarch64", "arm64"):
        return "nixos-asahi"
    if payload and payload.get("frameworkModel") == "13":
        return "nixos-fw13"
    if payload and payload.get("frameworkModel") == "16":
        return "nixos"
    return "nixos-generic"


def init_local(repo: Path, dry_run: bool) -> int:
    host = repo / "hosts" / "installed"
    if not (host / "install.json").is_file():
        raise Error(f"{host}/install.json does not exist; create a host with oligarchy-new-host first")
    if host.is_symlink():
        raise Error(f"{host} is a symbolic link; refusing to write through it")
    target = host / "local.nix"
    content = local_template()
    if exists(target):
        raise Error(f"{target} already exists; edit it instead. Nothing was overwritten")
    if dry_run:
        print(f"--- {target} ---")
        print(content, end="")
        return 0
    try:
        with open(target, "x", encoding="utf-8") as fh:
            fh.write(content)
    except FileExistsError as exc:
        raise Error(f"{target} already exists; nothing was overwritten") from exc
    os.chmod(target, 0o644)
    restore_owner(repo, [target])
    print(f"Created {target}")
    next_steps(repo)
    return 0


def new_host(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        prog="oligarchy-new-host",
        description="Create hosts/installed/ with your account, host name and detected hardware. "
        "Never overwrites an existing host and never installs or rebuilds the system.",
    )
    ap.add_argument("--flake", help="Oligarchy flake directory (default: current checkout, then /etc/nixos)")
    ap.add_argument("--user", help="account name (required)")
    ap.add_argument("--hostname", help="host name (default: current host name)")
    ap.add_argument("--profile", choices=["auto", *PROFILES], default="auto", help="hardware profile (default: auto)")
    ap.add_argument("--full-name", default=None, help="name used for Git commits")
    ap.add_argument("--email", help="email used for Git commits (default: unset)")
    ap.add_argument("--timezone", help="IANA time zone (default: current system time zone, or UTC)")
    ap.add_argument("--locale", help="UTF-8 locale, e.g. de_DE.UTF-8")
    ap.add_argument("--keyboard", help="xkb layout[:variant], e.g. de:nodeadkeys")
    ap.add_argument("--root", default="/", help="mounted target root to scan (default: /)")
    ap.add_argument("--hardware-config", help="use this hardware-configuration.nix instead of running nixos-generate-config")
    ap.add_argument("--firmware", choices=["efi", "bios"], help="boot firmware (default: detect)")
    ap.add_argument("--boot-device", help="BIOS only: disk for GRUB, e.g. /dev/sda")
    ap.add_argument("--interactive", action="store_true", help="ask for settings not given as flags")
    ap.add_argument("--init-local", action="store_true", help="only create a commented local.nix for an existing installed host")
    ap.add_argument("--dry-run", action="store_true", help="print the files without writing anything")
    a = ap.parse_args(argv)

    repo = find_flake(a.flake)
    host = repo / "hosts" / "installed"

    if a.init_local:
        others = [
            a.user, a.hostname, a.full_name, a.email, a.timezone, a.locale,
            a.keyboard, a.hardware_config, a.firmware, a.boot_device,
        ]
        if any(v is not None for v in others) or a.profile != "auto" or a.interactive or a.root != "/":
            raise Error("--init-local only creates local.nix; edit that file to change settings")
        return init_local(repo, a.dry_run)

    if exists(host):
        raise Error(
            f"{host} already exists; nothing was overwritten. "
            "Use oligarchy-new-host --init-local to add personal settings, or edit its local.nix"
        )

    root = Path(a.root).expanduser().resolve()
    if not root.is_dir():
        raise Error(f"--root {root} is not a directory")
    if root != Path("/") and not a.hardware_config and not os.path.ismount(root):
        raise Error(f"--root {root} is not a mount point; mount the target filesystems first")

    interactive = a.interactive or (a.user is None and sys.stdin.isatty())
    default_host = socket.gethostname().split(".")[0].lower()
    if not HOSTNAME_RE.fullmatch(default_host):
        default_host = "oligarchy"
    tz_default = current_timezone(root)
    locale_default = current_locale(root)

    if interactive:
        if a.user is None:
            sudo_user = os.environ.get("SUDO_USER")
            if not sudo_user and os.geteuid() != 0:
                sudo_user = os.environ.get("USER")
            if sudo_user in RESERVED:
                sudo_user = None
            a.user = ask("User name", sudo_user)
        if a.hostname is None:
            a.hostname = ask("Host name", default_host)
        if a.timezone is None:
            a.timezone = ask("Time zone", tz_default)
        if a.full_name is None:
            a.full_name = ask("Full name for Git", a.user)
        if a.email is None:
            a.email = ask("Email for Git (optional, Enter to skip)", "") or None

    if a.user is None:
        raise Error("--user is required (or run in a terminal for interactive setup)")
    user = a.user
    if not USERNAME_RE.fullmatch(user) or user in RESERVED or user.startswith("nixbld"):
        raise Error(f"invalid user name {user!r}; use a non-system lowercase Linux account name")
    hostname = a.hostname if a.hostname is not None else default_host
    if not HOSTNAME_RE.fullmatch(hostname):
        raise Error(f"invalid host name {hostname!r}; use 1-63 lowercase letters, digits or '-', not starting or ending with '-'")
    tz = a.timezone if a.timezone is not None else tz_default
    validate_timezone(tz)
    full_name = a.full_name if a.full_name else user
    check_text("full name", full_name)
    if a.email is not None:
        check_text("email", a.email)
        if not EMAIL_RE.fullmatch(a.email):
            raise Error(f"invalid email address {a.email!r}")

    locale = normalize_locale(a.locale) if a.locale is not None else locale_default
    keyboard = None
    if a.keyboard is not None:
        m = KEYBOARD_RE.fullmatch(a.keyboard)
        if not m:
            raise Error(f"invalid keyboard {a.keyboard!r}; use e.g. us or de:nodeadkeys")
        keyboard = {"layout": m.group(1), "variant": m.group(2) or "", "consoleKeyMap": None}

    firmware = a.firmware or ("efi" if Path("/sys/firmware/efi").is_dir() else "bios")
    if firmware == "bios":
        if not a.boot_device:
            raise Error("BIOS boot needs --boot-device /dev/sdX (the disk, not a partition)")
        if not re.fullmatch(r"/dev/[A-Za-z0-9_./+-]+", a.boot_device) or ".." in Path(a.boot_device).parts:
            raise Error(f"invalid --boot-device {a.boot_device!r}")
    elif a.boot_device:
        raise Error("--boot-device is only used with BIOS firmware")

    detector = load_detector()
    payload = None
    if platform.machine().lower() not in ("aarch64", "arm64"):
        payload, _, _ = detector.detect_platform()
    profile = suggested_profile(payload) if a.profile == "auto" else a.profile

    if a.hardware_config:
        hardware = Path(a.hardware_config).expanduser().read_text(encoding="utf-8")
    else:
        exe = shutil.which("nixos-generate-config")
        if not exe:
            raise Error("nixos-generate-config not found; run this on NixOS or pass --hardware-config FILE")
        cmd = [exe]
        if root != Path("/"):
            cmd += ["--root", str(root)]
        cmd.append("--show-hardware-config")
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        except OSError as exc:
            raise Error(f"could not run nixos-generate-config: {exc}") from exc
        if res.returncode != 0:
            raise Error(
                "nixos-generate-config failed; try again with sudo.\n" + res.stderr.strip()
            )
        hardware = res.stdout

    if "fileSystems" not in hardware:
        raise Error("the hardware configuration contains no fileSystems; refusing to create an unbootable host")
    if "FILL-IN" in hardware:
        raise Error("the hardware configuration still contains FILL-IN placeholders; use a real hardware scan")
    if "SPDX-License-Identifier" not in hardware:
        hardware = HEADER + "\n" + hardware

    install = {
        "schema": 1,
        "distro": "Oligarchy",
        "profile": profile,
        "hostname": hostname,
        "timeZone": tz,
        "locale": {"LANG": locale} if locale else None,
        "keyboard": keyboard,
        "user": {"name": user, "fullName": full_name, "autologin": False},
        "boot": {
            "firmware": firmware,
            "device": a.boot_device if firmware == "bios" else None,
            "btrfsRoot": False,
            "grubCryptodisk": False,
        },
        "luks": {"swap": [], "keyFile": []},
    }
    files = {
        "install.json": json.dumps(install, indent=2, sort_keys=True, ensure_ascii=False) + "\n",
        "hardware-configuration.nix": hardware,
        "local.nix": local_template(a.email),
    }
    if payload is not None and profile == "nixos-generic":
        files["platform.json"] = json.dumps(payload, indent=2, sort_keys=True) + "\n"

    if a.dry_run:
        for name, content in files.items():
            print(f"--- {host / name} ---")
            print(content, end="" if content.endswith("\n") else "\n")
        print("Dry run: nothing was written.")
        return 0

    hosts = repo / "hosts"
    if hosts.is_symlink():
        raise Error(f"{hosts} is a symbolic link; refusing to write through it")
    hosts.mkdir(exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".installed-", dir=hosts))
    try:
        for name, content in files.items():
            p = stage / name
            p.write_text(content, encoding="utf-8")
            os.chmod(p, 0o644)
        os.chmod(stage, 0o755)
        restore_owner(repo, [stage, *stage.iterdir()])
        rename_noreplace(stage, host)
    finally:
        if stage.exists():
            shutil.rmtree(stage)

    print(f"Created {host} (profile {profile}, user {user}, host {hostname}, time zone {tz}).")
    print(f"If {user} is a new account, set its password after the first switch: sudo passwd {shlex.quote(user)}")
    next_steps(repo)
    return 0


def read_json(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise Error(f"missing {path}") from exc
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise Error(f"cannot read {path}: {exc}") from exc
    if not isinstance(data, dict):
        raise Error(f"{path} must contain a JSON object")
    return data


def doctor(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        prog="oligarchy-doctor",
        description="Read-only checks of an Oligarchy host configuration before rebuilding.",
    )
    ap.add_argument("--flake", help="Oligarchy flake directory (default: current checkout, then /etc/nixos)")
    ap.add_argument("--eval", action="store_true", help="also evaluate the installed system with Nix (slower)")
    a = ap.parse_args(argv)
    repo = find_flake(a.flake)
    host = repo / "hosts" / "installed"
    errors: list[str] = []
    warnings: list[str] = []

    def ok(msg: str) -> None:
        print(f"OK    {msg}")

    print(f"Oligarchy configuration: {repo}")
    q = shlex.quote(str(repo))

    if not exists(host):
        errors.append(
            "hosts/installed does not exist. Create it with: "
            f"oligarchy-new-host --flake {q} --user <name> --hostname <host>"
        )
    else:
        install = None
        try:
            install = read_json(host / "install.json")
        except Error as exc:
            errors.append(str(exc))
        if install is not None:
            if install.get("schema") != 1:
                errors.append(f"install.json has unsupported schema {install.get('schema')!r}; expected 1")
            profile = install.get("profile")
            if profile not in PROFILES:
                errors.append(f"install.json names unknown profile {profile!r}")
            user = install.get("user")
            boot = install.get("boot")
            if not isinstance(install.get("hostname"), str) or not install.get("hostname"):
                errors.append("install.json has no hostname")
            if user is not None and (not isinstance(user, dict) or not isinstance(user.get("name"), str) or not user.get("name")):
                errors.append("install.json has an invalid user")
            if not isinstance(boot, dict) or boot.get("firmware") not in ("efi", "bios"):
                errors.append("install.json has no valid boot firmware")
            elif boot.get("firmware") == "bios" and not boot.get("device"):
                errors.append("install.json uses BIOS boot but names no boot device")
            name = user.get("name") if isinstance(user, dict) else None
            ok(
                f"initial settings: profile={profile}, host={install.get('hostname')}, "
                f"user={name or '(unset)'}, time zone={install.get('timeZone') or '(default)'}"
            )

        hw = host / "hardware-configuration.nix"
        try:
            text = hw.read_text(encoding="utf-8")
            if "FILL-IN" in text:
                errors.append(f"{hw} contains FILL-IN disk placeholders")
            elif "fileSystems" not in text:
                errors.append(f"{hw} contains no fileSystems")
            else:
                ok("hardware configuration is present")
        except (OSError, UnicodeError) as exc:
            errors.append(f"cannot read {hw}: {exc}")

        plat = host / "platform.json"
        if exists(plat):
            try:
                data = read_json(plat)
                if data.get("schema") != 1:
                    errors.append(f"platform.json has unsupported schema {data.get('schema')!r}; expected 1")
                else:
                    ok(f"detected hardware: cpu={data.get('cpu')}, gpu={data.get('gpu')}")
            except Error as exc:
                errors.append(str(exc))
        elif install is not None and install.get("profile") == "nixos-generic":
            warnings.append(
                "no platform.json: nixos-generic will use basic graphics. Record hardware with "
                f"oligarchy-hw-detect --write-platform {shlex.quote(str(plat))}"
            )

        local = host / "local.nix"
        if exists(local):
            parser = shutil.which("nix-instantiate")
            if parser:
                try:
                    res = subprocess.run(
                        [parser, "--parse", str(local)],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.PIPE,
                        text=True,
                        check=False,
                    )
                    if res.returncode == 0:
                        ok("local.nix parses as Nix")
                    else:
                        errors.append(f"local.nix does not parse: {res.stderr.strip()}")
                except OSError as exc:
                    warnings.append(f"could not parse local.nix: {exc}")
            else:
                warnings.append("nix-instantiate not found; skipped local.nix syntax check")
        else:
            warnings.append(
                "no local.nix yet; create one with "
                f"oligarchy-new-host --flake {q} --init-local"
            )

        if git_root(repo):
            res = git(repo, "ls-files", "-z", "--", "hosts/installed")
            if res is None or res.returncode != 0:
                detail = res.stderr.strip() if res is not None else "git not found"
                errors.append(f"could not check git tracking: {detail}")
            else:
                tracked = set(filter(None, res.stdout.split("\0")))
                missing = []
                for p in sorted(host.rglob("*")):
                    if p.is_file() or p.is_symlink():
                        rel = p.relative_to(repo).as_posix()
                        if rel not in tracked:
                            missing.append(rel)
                if missing:
                    errors.append(
                        "Git does not track these files, so Nix ignores them: "
                        + ", ".join(missing)
                        + f". Run: git -C {q} add hosts/installed"
                    )
                else:
                    ok("all hosts/installed files are tracked by Git")
        else:
            ok("not a Git checkout; Nix reads the directory directly")

        email = None
        local = host / "local.nix"
        if local.is_file():
            try:
                for line in local.read_text(encoding="utf-8").splitlines():
                    if re.match(r"\s*custom\.user\.email\s*=", line):
                        email = line
            except (OSError, UnicodeError):
                pass
        if email is None:
            g = git(repo, "config", "--get", "user.email")
            if g is None or g.returncode != 0 or not g.stdout.strip():
                warnings.append(
                    "no Git email found in the usual places; set custom.user.email in local.nix "
                    "before making commits"
                )

    if not (repo / "flake.lock").is_file():
        errors.append("flake.lock is missing; restore it from the Oligarchy repository")

    try:
        free = shutil.disk_usage(repo).free
        if free < 5 * 1024**3:
            warnings.append(f"only {free / 1024**3:.1f} GiB free on the configuration's filesystem; rebuilds may need more")
    except OSError:
        pass

    if a.eval and not errors:
        nix = shutil.which("nix")
        if not nix:
            errors.append("nix not found; cannot evaluate")
        else:
            cmd = [
                nix, "eval", "--raw", "--no-update-lock-file",
                f"{repo}#nixosConfigurations.installed.config.system.build.toplevel.drvPath",
            ]
            res = subprocess.run(cmd, check=False)
            if res.returncode == 0:
                print()
                ok("installed system evaluates")
            else:
                errors.append("Nix evaluation failed; see the error above")

    for w in warnings:
        print(f"WARN  {w}")
    for e in errors:
        print(f"ERROR {e}")
    print()
    if exists(host / "install.json"):
        print(f"Rebuild with: sudo nixos-rebuild switch --flake {q}#installed")
    print(f"{len(errors)} error(s), {len(warnings)} warning(s).")
    return 1 if errors else 0


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    prog = os.path.basename(sys.argv[0])
    try:
        if prog.endswith("oligarchy-doctor"):
            return doctor(args)
        if prog.endswith("oligarchy-new-host"):
            return new_host(args)
        if args and args[0] in ("new-host", "doctor"):
            return (new_host if args[0] == "new-host" else doctor)(args[1:])
        print("usage: onboarding.py {new-host|doctor} [options]", file=sys.stderr)
        return 2
    except PermissionError as exc:
        print(f"{prog}: permission denied: {exc.filename or exc}. Retry with sudo.", file=sys.stderr)
        return 1
    except (Error, OSError, UnicodeError) as exc:
        print(f"{prog}: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print(f"\n{prog}: interrupted", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
