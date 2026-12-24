# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 DeMoD LLC.
#
# installer-unit — the Calamares job and its packaging (vendored from ArchibaldOS tests/installer-unit.nix).
#   1. installer/calamares/tests/test_distroinstall.py against the REAL
#      upstream nixos job of this nixpkgs (the helpers it borrows are
#      exercised as shipped);
#   2. the extended calamares-nixos-extensions builds, and its settings.conf
#      runs distroinstall where upstream runs nixos;
#   3. the drift guard refuses an upstream whose sequence changed (built
#      against a doctored upstream and required to FAIL);
#   4. the CLI's --dry-run prints the install.json the job would write.
{ pkgs, extensions, cli, hwDetect }:

let
  upstream = pkgs.calamares-nixos-extensions;
  doctored = pkgs.runCommand "calamares-nixos-extensions-doctored" { inherit (upstream) version; } ''
    cp -r ${upstream} $out; chmod -R u+w $out
    sed -i 's/^  - nixos$/  - nixos\n  - somethingnew/' $out/etc/calamares/settings.conf
  '';
  drift = pkgs.testers.testBuildFailure (extensions.override { calamares-nixos-extensions = doctored; });
in
pkgs.runCommand "installer-unit"
{ nativeBuildInputs = [ pkgs.python3 pkgs.gnugrep ]; }
  ''
        set -euo pipefail
        cp -r ${../../installer} installer; chmod -R u+w installer
        UPSTREAM_JOB=${upstream}/lib/calamares/modules/nixos/main.py \
          python3 -W error::ResourceWarning -m unittest -v installer/calamares/tests/test_distroinstall.py 2>&1 | tee log
        grep -q '^OK' log

        s=${extensions}/etc/calamares/settings.conf
        grep -qx '  - distroinstall' $s || { echo "FAIL: distroinstall not in the exec sequence"; exit 1; }
        ! grep -qx '  - nixos' <(sed -n '/^- exec:/,/^- show:/p' $s) || { echo "FAIL: nixos still runs in exec"; exit 1; }
        grep -qx '  - packagechooser@profile' $s || { echo "FAIL: no profile page"; exit 1; }
        test -f ${extensions}/lib/calamares/modules/nixos/main.py || { echo "FAIL: plain has nothing to delegate to"; exit 1; }
        echo "PASS: settings.conf runs distroinstall, shows the profile page, keeps nixos for plain"

        grep -q 'changed its sequence' ${drift}/testBuildFailure.log \
          || { echo "FAIL: the drift guard did not name the change"; cat ${drift}/testBuildFailure.log; exit 1; }
        echo "PASS: a doctored upstream sequence fails the build, and says why"

        ${cli}/bin/oligarchy-install --dry-run --profile nixos-fw13 --user maria --hostname werkbank \
          --timezone Europe/Berlin --locale de_DE.UTF-8 --keyboard de:nodeadkeys --boot-device /dev/sda \
          > dry.json 2>dry.err
        python3 -c 'import json,sys; d=json.load(open("dry.json")); assert d["profile"]=="nixos-fw13" and d["user"]["name"]=="maria" and d["timeZone"]=="Europe/Berlin" and d["keyboard"]["variant"]=="nodeadkeys", d'
        grep -q 'nixos-install --no-root-passwd --root /mnt --flake /mnt/etc/nixos#installed' dry.err
        echo "PASS: oligarchy-install --dry-run prints the install.json and the install command"

        # ── oligarchy-hw-detect --write-platform against fake sysfs/proc/lspci ──
        make_fake_env() {
          local root="$1"
          mkdir -p "$root/sys/class/dmi/id" "$root/sys/class/power_supply" "$root/proc/bus/input" "$root/bin"
        }

        # Case 1: Desktop NVIDIA (with a wireless mouse Device battery that must be ignored)
        make_fake_env "$TMPDIR/hw-desktop"
        echo "ASUS" > "$TMPDIR/hw-desktop/sys/class/dmi/id/sys_vendor"
        echo "ROG STRIX B650" > "$TMPDIR/hw-desktop/sys/class/dmi/id/product_name"
        echo "3" > "$TMPDIR/hw-desktop/sys/class/dmi/id/chassis_type"
        mkdir -p "$TMPDIR/hw-desktop/sys/class/power_supply/hidpp_battery_0"
        echo "Battery" > "$TMPDIR/hw-desktop/sys/class/power_supply/hidpp_battery_0/type"
        echo "Device" > "$TMPDIR/hw-desktop/sys/class/power_supply/hidpp_battery_0/scope"
        printf 'processor	: 0
    vendor_id	: AuthenticAMD
    ' > "$TMPDIR/hw-desktop/proc/cpuinfo"
        printf 'N: Name="USB Optical Mouse"
    ' > "$TMPDIR/hw-desktop/proc/bus/input/devices"
        cat > "$TMPDIR/hw-desktop/bin/lspci" <<'EOF'
    #!/bin/sh
    if [ "$3" = "::0300" ]; then
      echo "0000:01:00.0 VGA compatible controller [0300]: NVIDIA Corporation AD102 [GeForce RTX 4090] [10de:2684] (rev a1)"
    fi
    EOF
        chmod +x "$TMPDIR/hw-desktop/bin/lspci"
        OLIGARCHY_SYSFS_ROOT="$TMPDIR/hw-desktop/sys"     OLIGARCHY_PROC_ROOT="$TMPDIR/hw-desktop/proc"     OLIGARCHY_LSPCI_BIN="$TMPDIR/hw-desktop/bin/lspci"       ${hwDetect}/bin/oligarchy-hw-detect --write-platform "$TMPDIR/hw-desktop/out/platform.json"
        python3 -c '
    import json
    d = json.load(open("'"$TMPDIR"'/hw-desktop/out/platform.json"))
    assert d["schema"] == 1, d
    assert d["cpu"] == "amd", d
    assert d["gpu"] == "nvidia", d
    assert d["hasDgpu"] is True, d
    assert d["formFactor"] == "desktop", d
    assert d["battery"] is False, d
    assert d["touchpad"] is False, d
    assert d["framework"] is False and d["frameworkModel"] is None, d
    assert d["prime"] is None, d
    '
        echo "PASS: oligarchy-hw-detect desktop NVIDIA (ignores Device-scope mouse battery)"

        # Case 2: AMD + NVIDIA laptop with hex PCI bus ID (0000:c5:00.0 -> PCI:197:0:0)
        make_fake_env "$TMPDIR/hw-amd-nv"
        echo "LENOVO" > "$TMPDIR/hw-amd-nv/sys/class/dmi/id/sys_vendor"
        echo "Legion Slim 5" > "$TMPDIR/hw-amd-nv/sys/class/dmi/id/product_name"
        echo "10" > "$TMPDIR/hw-amd-nv/sys/class/dmi/id/chassis_type"
        mkdir -p "$TMPDIR/hw-amd-nv/sys/class/power_supply/BAT0"
        echo "Battery" > "$TMPDIR/hw-amd-nv/sys/class/power_supply/BAT0/type"
        echo "System" > "$TMPDIR/hw-amd-nv/sys/class/power_supply/BAT0/scope"
        printf 'processor	: 0
    vendor_id	: AuthenticAMD
    ' > "$TMPDIR/hw-amd-nv/proc/cpuinfo"
        printf 'N: Name="MSFT0001:00 06CB:CE2D Touchpad"
    ' > "$TMPDIR/hw-amd-nv/proc/bus/input/devices"
        cat > "$TMPDIR/hw-amd-nv/bin/lspci" <<'EOF'
    #!/bin/sh
    if [ "$3" = "::0300" ]; then
      echo "0000:c5:00.0 VGA compatible controller [0300]: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1 [1002:15bf] (rev c1)"
    elif [ "$3" = "::0302" ]; then
      echo "0000:01:00.0 3D controller [0302]: NVIDIA Corporation AD107M [GeForce RTX 4060 Max-Q / Mobile] [10de:28e0] (rev a1)"
    fi
    EOF
        chmod +x "$TMPDIR/hw-amd-nv/bin/lspci"
        OLIGARCHY_SYSFS_ROOT="$TMPDIR/hw-amd-nv/sys"     OLIGARCHY_PROC_ROOT="$TMPDIR/hw-amd-nv/proc"     OLIGARCHY_LSPCI_BIN="$TMPDIR/hw-amd-nv/bin/lspci"       ${hwDetect}/bin/oligarchy-hw-detect --write-platform "$TMPDIR/hw-amd-nv/out/platform.json"
        python3 -c '
    import json
    d = json.load(open("'"$TMPDIR"'/hw-amd-nv/out/platform.json"))
    assert d["schema"] == 1, d
    assert d["cpu"] == "amd", d
    assert d["gpu"] == "amd-nvidia", d
    assert d["igpuVendor"] == "amd", d
    assert d["prime"] == {"igpuBusId": "PCI:197:0:0", "nvidiaBusId": "PCI:1:0:0"}, d
    assert d["formFactor"] == "laptop", d
    assert d["battery"] is True and d["touchpad"] is True, d
    assert d["framework"] is False, d
    '
        echo "PASS: oligarchy-hw-detect AMD+NVIDIA laptop converts hex 0000:c5:00.0 -> PCI:197:0:0"

        # Case 3: Framework 16 with dual AMD GPUs (dGPU + iGPU) + default human report
        make_fake_env "$TMPDIR/hw-fw16"
        echo "Framework" > "$TMPDIR/hw-fw16/sys/class/dmi/id/sys_vendor"
        echo "Laptop 16 (AMD Ryzen 7040 Series)" > "$TMPDIR/hw-fw16/sys/class/dmi/id/product_name"
        echo "10" > "$TMPDIR/hw-fw16/sys/class/dmi/id/chassis_type"
        mkdir -p "$TMPDIR/hw-fw16/sys/class/power_supply/BAT1"
        echo "Battery" > "$TMPDIR/hw-fw16/sys/class/power_supply/BAT1/type"
        printf 'processor	: 0
    vendor_id	: AuthenticAMD
    ' > "$TMPDIR/hw-fw16/proc/cpuinfo"
        printf 'N: Name="PIXA3854:00 093A:0274 Touchpad"
    ' > "$TMPDIR/hw-fw16/proc/bus/input/devices"
        cat > "$TMPDIR/hw-fw16/bin/lspci" <<'EOF'
    #!/bin/sh
    if [ "$3" = "::0300" ]; then
      echo "0000:03:00.0 VGA compatible controller [0300]: Advanced Micro Devices, Inc. [AMD/ATI] Navi 33 [Radeon RX 7700S] [1002:7480] (rev c1)"
      echo "0000:c5:00.0 VGA compatible controller [0300]: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1 [1002:15bf] (rev c1)"
    fi
    EOF
        chmod +x "$TMPDIR/hw-fw16/bin/lspci"
        OLIGARCHY_SYSFS_ROOT="$TMPDIR/hw-fw16/sys"     OLIGARCHY_PROC_ROOT="$TMPDIR/hw-fw16/proc"     OLIGARCHY_LSPCI_BIN="$TMPDIR/hw-fw16/bin/lspci"       ${hwDetect}/bin/oligarchy-hw-detect --write-platform "$TMPDIR/hw-fw16/out/platform.json"
        python3 -c '
    import json
    d = json.load(open("'"$TMPDIR"'/hw-fw16/out/platform.json"))
    assert d["schema"] == 1, d
    assert d["framework"] is True and d["frameworkModel"] == "16", d
    assert d["gpu"] == "amd" and d["hasDgpu"] is True, d
    assert d["dgpuPciId"] == "0000:03:00.0", d
    assert d["formFactor"] == "laptop" and d["battery"] is True and d["touchpad"] is True, d
    '
        OLIGARCHY_SYSFS_ROOT="$TMPDIR/hw-fw16/sys"     OLIGARCHY_PROC_ROOT="$TMPDIR/hw-fw16/proc"     OLIGARCHY_LSPCI_BIN="$TMPDIR/hw-fw16/bin/lspci"       ${hwDetect}/bin/oligarchy-hw-detect > "$TMPDIR/hw-fw16/report.txt"
        grep -q 'Suggested flake target: nixos (Framework 16 AMD)' "$TMPDIR/hw-fw16/report.txt"
        echo "PASS: oligarchy-hw-detect detects Framework 16 dual AMD GPUs and human report"

        # The installer's default target is the hardware-neutral nixos-generic.
        grep -q '"default":"nixos-generic"' ${extensions}/etc/calamares/modules/packagechooser-profile.conf \
          || { echo "FAIL: the target page default is not nixos-generic"; exit 1; }
        grep -q '"defaultProfile":"nixos-generic"' ${extensions}/etc/calamares/modules/distroinstall.conf \
          || { echo "FAIL: distroinstall defaultProfile is not nixos-generic"; exit 1; }
        grep -q '"defaultProfile":"nixos-generic"' ${cli}/libexec/oligarchy-install/distroinstall.json \
          || { echo "FAIL: oligarchy-install defaultProfile is not nixos-generic"; exit 1; }
        echo "PASS: the installer default target is nixos-generic (target page, distroinstall, CLI)"

        # prepareHook (vendored distroinstall): both installers run
        # oligarchy-hw-detect --write-platform <hosts/installed>/platform.json
        # after hosts/installed/ is written and before nixos-install.
        want=$(python3 -c 'import json,sys; print(json.dumps({"prepareHook": [sys.argv[1] + "/bin/oligarchy-hw-detect", "--write-platform", "{installedDir}/platform.json"]}, separators=(",", ":"))[1:-1])' ${hwDetect})
        grep -qF "$want" ${extensions}/etc/calamares/modules/distroinstall.conf           || { echo "FAIL: distroinstall.conf prepareHook is not oligarchy-hw-detect --write-platform {installedDir}/platform.json"; cat ${extensions}/etc/calamares/modules/distroinstall.conf; exit 1; }
        grep -qF "$want" ${cli}/libexec/oligarchy-install/distroinstall.json           || { echo "FAIL: oligarchy-install distroinstall.json prepareHook is not oligarchy-hw-detect --write-platform {installedDir}/platform.json"; cat ${cli}/libexec/oligarchy-install/distroinstall.json; exit 1; }
        test -x ${hwDetect}/bin/oligarchy-hw-detect
        echo "PASS: Calamares and oligarchy-install run oligarchy-hw-detect --write-platform as prepareHook"

        touch $out
  ''
