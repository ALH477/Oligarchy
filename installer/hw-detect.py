# SPDX-License-Identifier: BSD-3-Clause
"""Hardware & firmware detector for Oligarchy installer and live ISO.

Probes DMI, CPU, PCI GPUs, power supplies, and input devices.
  - Default mode: prints a human-readable hardware summary, suggested flake
    target, locale status, and optional fwupd/LVFS firmware check.
  - --write-platform <PATH>: atomically writes schema-1 JSON for
    hosts/installed/platform.json (read by installer/platform.nix).

Environment overrides for deterministic testing:
  OLIGARCHY_SYSFS_ROOT  (default: /sys)
  OLIGARCHY_PROC_ROOT   (default: /proc)
  OLIGARCHY_LSPCI_BIN   (default: lspci)
  OLIGARCHY_UDEVADM_BIN (default: udevadm)
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

LAPTOP_CHASSIS = {8, 9, 10, 11, 14, 30, 31, 32}
DESKTOP_CHASSIS = {3, 4, 6, 7, 13}

PCI_LINE_RE = re.compile(
    r"^([0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F])\s+"
    r".*?\[([0-9a-fA-F]{4})\]:\s+.*?\[([0-9a-fA-F]{4}):([0-9a-fA-F]{4})\]"
)


@dataclass(frozen=True)
class GpuDevice:
    addr: str
    pci_class: str
    vendor: str
    device: str


def read_text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return None


def pci_to_prime(addr: str) -> str:
    """Convert lspci -Dnn address DDDD:BB:DD.F (hex) to NixOS PCI:B:D:F (decimal)."""
    m = re.match(
        r"^[0-9a-fA-F]{4}:([0-9a-fA-F]{2}):([0-9a-fA-F]{2})\.([0-9a-fA-F])$",
        addr,
    )
    if not m:
        raise ValueError(f"Unexpected PCI address format: {addr!r}")
    bus = int(m.group(1), 16)
    dev = int(m.group(2), 16)
    fn = int(m.group(3), 16)
    return f"PCI:{bus}:{dev}:{fn}"


def probe_dmi(sysfs: Path) -> tuple[str, str, str | None, bool, str | None]:
    dmi = sysfs / "class" / "dmi" / "id"
    vendor = read_text(dmi / "sys_vendor") or "unknown"
    product = read_text(dmi / "product_name") or "unknown"
    chassis_raw = read_text(dmi / "chassis_type")

    form_factor: str | None = None
    if chassis_raw and chassis_raw.isdigit():
        chassis = int(chassis_raw)
        if chassis in LAPTOP_CHASSIS:
            form_factor = "laptop"
        elif chassis in DESKTOP_CHASSIS:
            form_factor = "desktop"

    if "Laptop 13" in product:
        framework = True
        framework_model: str | None = "13"
    elif "Laptop 16" in product:
        framework = True
        framework_model = "16"
    else:
        framework = False
        framework_model = None

    return vendor, product, form_factor, framework, framework_model


def probe_cpu(proc: Path) -> str:
    cpuinfo = read_text(proc / "cpuinfo") or ""
    for line in cpuinfo.splitlines():
        if line.startswith("vendor_id"):
            parts = line.split(":", 1)
            if len(parts) == 2:
                vid = parts[1].strip()
                if vid == "GenuineIntel":
                    return "intel"
                if vid == "AuthenticAMD":
                    return "amd"
    return "amd"


def probe_gpus(lspci_bin: str) -> list[GpuDevice]:
    seen: dict[str, GpuDevice] = {}
    for pci_class in ("0300", "0302", "0380"):
        try:
            res = subprocess.run(
                [lspci_bin, "-Dnn", "-d", f"::{pci_class}"],
                capture_output=True,
                text=True,
                check=False,
            )
        except OSError:
            continue
        if res.returncode != 0:
            continue
        for line in res.stdout.splitlines():
            m = PCI_LINE_RE.match(line.strip())
            if not m:
                continue
            addr = m.group(1).lower()
            cls = m.group(2).lower()
            vendor = m.group(3).lower()
            device = m.group(4).lower()
            if addr not in seen:
                seen[addr] = GpuDevice(addr=addr, pci_class=cls, vendor=vendor, device=device)
    return list(seen.values())


def pick_discrete_amd(amd_gpus: list[GpuDevice]) -> GpuDevice:
    """Choose the discrete AMD GPU when 2+ AMD GPUs are present."""
    def sort_key(g: GpuDevice) -> tuple[int, int, str]:
        parts = g.addr.split(":")
        bus = int(parts[1], 16)
        dev_fn = parts[2]
        # Integrated GPUs typically sit at 00:02.0 or on a high APU internal bus (e.g. c5:00.0).
        is_bus0_igpu = 1 if (bus == 0 and dev_fn.startswith("02.")) else 0
        # Prefer VGA class (0300) over generic display controller (0380), then lower non-zero bus.
        class_rank = 0 if g.pci_class == "0300" else 1
        return (is_bus0_igpu, class_rank, f"{bus:02x}:{dev_fn}")

    return sorted(amd_gpus, key=sort_key)[0]


def classify_gpus(gpus: list[GpuDevice]) -> tuple[str, bool, str | None, str | None, dict[str, str] | None]:
    amd = [g for g in gpus if g.vendor == "1002"]
    intel = [g for g in gpus if g.vendor == "8086"]
    nvidia = [g for g in gpus if g.vendor == "10de"]

    if intel and nvidia:
        return (
            "nvidia-optimus",
            True,
            None,
            "intel",
            {
                "igpuBusId": pci_to_prime(intel[0].addr),
                "nvidiaBusId": pci_to_prime(nvidia[0].addr),
            },
        )
    if amd and nvidia:
        return (
            "amd-nvidia",
            True,
            None,
            "amd",
            {
                "igpuBusId": pci_to_prime(amd[0].addr),
                "nvidiaBusId": pci_to_prime(nvidia[0].addr),
            },
        )
    if nvidia:
        return ("nvidia", True, None, None, None)
    if amd:
        if len(amd) >= 2:
            dgpu = pick_discrete_amd(amd)
            return ("amd", True, dgpu.addr, None, None)
        return ("amd", False, None, None, None)
    if intel:
        return ("intel", False, None, None, None)
    return ("auto", False, None, None, None)


def probe_battery(sysfs: Path) -> bool:
    ps_dir = sysfs / "class" / "power_supply"
    if not ps_dir.is_dir():
        return False
    try:
        entries = sorted(ps_dir.iterdir())
    except OSError:
        return False
    for entry in entries:
        ps_type = read_text(entry / "type")
        if ps_type != "Battery":
            continue
        scope = read_text(entry / "scope") or ""
        if scope != "Device":
            return True
    return False


def probe_touchpad(proc: Path, sysfs_overridden: bool, udevadm_bin: str | None) -> bool:
    devices = read_text(proc / "bus" / "input" / "devices")
    if devices and "touchpad" in devices.lower():
        return True
    if not sysfs_overridden or udevadm_bin:
        exe = udevadm_bin or shutil.which("udevadm")
        if exe:
            try:
                res = subprocess.run(
                    [exe, "info", "--export-db"],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                if res.returncode == 0 and "ID_INPUT_TOUCHPAD=1" in res.stdout:
                    return True
            except OSError:
                pass
    return False


def detect_platform() -> tuple[dict[str, object], str, str]:
    sysfs_env = os.environ.get("OLIGARCHY_SYSFS_ROOT")
    proc_env = os.environ.get("OLIGARCHY_PROC_ROOT")
    lspci_bin = os.environ.get("OLIGARCHY_LSPCI_BIN", "lspci")
    udevadm_env = os.environ.get("OLIGARCHY_UDEVADM_BIN")

    sysfs = Path(sysfs_env) if sysfs_env else Path("/sys")
    proc = Path(proc_env) if proc_env else Path("/proc")

    vendor, product, form_factor, framework, framework_model = probe_dmi(sysfs)
    cpu = probe_cpu(proc)
    gpus = probe_gpus(lspci_bin)
    gpu, has_dgpu, dgpu_pci_id, igpu_vendor, prime = classify_gpus(gpus)
    battery = probe_battery(sysfs)
    touchpad = probe_touchpad(proc, sysfs_overridden=bool(sysfs_env), udevadm_bin=udevadm_env)

    payload: dict[str, object] = {
        "schema": 1,
        "cpu": cpu,
        "gpu": gpu,
        "hasDgpu": has_dgpu,
        "dgpuPciId": dgpu_pci_id,
        "rocmGfxOverride": None,
        "igpuVendor": igpu_vendor,
        "prime": prime,
        "formFactor": form_factor,
        "battery": battery,
        "touchpad": touchpad,
        "framework": framework,
        "frameworkModel": framework_model,
    }
    return payload, vendor, product


def write_platform_atomic(path: Path, payload: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    rendered = json.dumps(payload, indent=2, sort_keys=True) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=".platform.", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(rendered)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def print_human_report(
    payload: dict[str, object], vendor: str, product: str, check_firmware: bool = True
) -> None:
    print("== Oligarchy hardware + firmware check ==")
    print()
    print(f"DMI vendor/product: {vendor} / {product}")
    print(
        f"Detected platform:  cpu={payload['cpu']} gpu={payload['gpu']} "
        f"formFactor={payload['formFactor'] or 'unknown'} "
        f"battery={payload['battery']} touchpad={payload['touchpad']}"
    )
    if payload["prime"]:
        prime = payload["prime"]
        assert isinstance(prime, dict)
        print(f"PRIME bus IDs:      iGPU={prime['igpuBusId']} nvidia={prime['nvidiaBusId']}")
    if payload["dgpuPciId"]:
        print(f"Discrete AMD GPU:   {payload['dgpuPciId']}")

    if payload["frameworkModel"] == "13":
        target = "nixos-fw13 (Framework 13 AMD)"
        profile_id = "nixos-fw13"
    elif payload["frameworkModel"] == "16":
        target = "nixos (Framework 16 AMD)"
        profile_id = "nixos"
    else:
        target = "nixos-generic (Generic x86_64 — auto-detected)"
        profile_id = "nixos-generic"

    print(f"Suggested flake target: {target}")
    print()
    print("To install:")
    print("  - Graphical: run the installer and pick this target on its Target page.")
    print("    It installs Oligarchy itself, with your language, keyboard and time zone.")
    print("  - From a TTY: partition + mount your disks under /mnt, then")
    print(f"      sudo oligarchy-install --profile {profile_id} --user <name> --hostname <host>")
    print("  Both installers record the detected hardware automatically.")
    print("  Either way /etc/nixos on the new system is this flake. Rebuild it with")
    print("      sudo nixos-rebuild switch --flake /etc/nixos#installed")
    print("  Already running NixOS? In an Oligarchy checkout, create your own host with")
    print(f"      sudo python3 installer/onboarding.py new-host --profile {profile_id} --interactive")
    print()

    print("== Locale (what this install is about to set) ==")
    localectl = shutil.which("localectl")
    if localectl:
        res = subprocess.run([localectl, "status"], capture_output=True, text=True, check=False)
        if res.returncode == 0 and res.stdout.strip():
            for line in res.stdout.splitlines():
                print(f"  {line}")
        else:
            print("  localectl produced nothing.")
    else:
        print("  localectl not present on this image.")
    print("  The installer carries this into the new system by itself. Installed")
    print("  plain NixOS instead, or another way? Clone the flake and run")
    print("  oligarchy-new-host (see docs/onboarding.md): it keeps the current")
    print("  time zone and locale. On an installed Oligarchy system, change them")
    print("  in /etc/nixos/hosts/installed/local.nix.")
    print()

    if not check_firmware:
        return
    fwupdmgr = shutil.which("fwupdmgr")
    if fwupdmgr:
        print("== Firmware (BIOS/EC) check via fwupd/LVFS ==")
        subprocess.run([fwupdmgr, "get-devices"], check=False)
        print()
        upd = subprocess.run([fwupdmgr, "get-updates"], check=False)
        if upd.returncode == 0:
            print()
            try:
                ans = input("Apply pending firmware updates now, before installing? [y/N] ").strip()
            except EOFError:
                ans = ""
            if ans in ("y", "Y"):
                subprocess.run([fwupdmgr, "update"], check=False)
            else:
                print("Skipping — run 'fwupdmgr update' later from the installed system.")
        else:
            print("No pending updates, or fwupd couldn't reach LVFS (offline install?).")
    else:
        print("fwupdmgr not present on this image.")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="oligarchy-hw-detect",
        description="Probe hardware and optionally write hosts/installed/platform.json.",
    )
    parser.add_argument(
        "--write-platform",
        metavar="PATH",
        help="Atomically write schema-1 platform.json to PATH and exit.",
    )
    parser.add_argument(
        "--no-firmware",
        action="store_true",
        help="Only report hardware; skip the firmware check and its update prompt.",
    )
    args = parser.parse_args(argv)

    payload, vendor, product = detect_platform()
    if args.write_platform:
        out_path = Path(args.write_platform)
        write_platform_atomic(out_path, payload)
        print(f"Wrote platform configuration (schema 1) to {out_path}")
        return 0

    print_human_report(payload, vendor, product, check_firmware=not args.no_firmware)
    return 0


if __name__ == "__main__":
    sys.exit(main())
