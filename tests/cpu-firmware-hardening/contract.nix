# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause

# cpu-firmware-hardening-contract — opt-in defaults, host integration,
# conflict detection and the read-only audit command.
#   nix build .#cpu-firmware-hardening-contract
{ pkgs, nixpkgs, hosts }:

let
  lib = pkgs.lib;
  modulePath = ../../modules/security/cpu-firmware-hardening.nix;

  eval = system: modules: (nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      {
        fileSystems."/" = {
          device = "none";
          fsType = "tmpfs";
        };
        boot.loader.grub.device = "nodev";
        system.stateVersion = "26.05";
      }
    ] ++ modules;
  }).config;

  standalone = settings: eval "x86_64-linux" [
    modulePath
    { custom.security.cpuFirmwareHardening = settings; }
  ];

  base = eval "x86_64-linux" [ ];
  disabled = standalone { };
  disabledSettings = standalone {
    enable = false;
    blacklist = {
      intelME = true;
      amdPsp = true;
    };
    microcode = {
      intel = false;
      amd = false;
      disableLoader = true;
    };
    mitigations = "auto,nosmt";
    iommu = true;
  };
  enabled = standalone { enable = true; };
  intel = standalone {
    enable = true;
    blacklist.intelME = true;
  };
  amd = standalone {
    enable = true;
    blacklist.amdPsp = true;
  };
  allSettings = {
    enable = true;
    blacklist = {
      intelME = true;
      amdPsp = true;
    };
    mitigations = "auto,nosmt";
    iommu = true;
  };
  all = standalone allSettings;
  optOut = standalone {
    enable = true;
    microcode = {
      intel = false;
      amd = false;
      disableLoader = true;
    };
  };
  intelOnlyOff = standalone {
    enable = true;
    microcode.intel = false;
  };
  invalidLoader = standalone {
    enable = true;
    microcode.disableLoader = true;
  };
  armDisabled = eval "aarch64-linux" [ modulePath ];
  armEnabled = eval "aarch64-linux" [
    modulePath
    { custom.security.cpuFirmwareHardening.enable = true; }
  ];

  conflict = extra: eval "x86_64-linux" [
    modulePath
    { custom.security.cpuFirmwareHardening = allSettings; }
    extra
  ];

  host = name: settings: (hosts.${name}.extendModules {
    modules = [{ custom.security.cpuFirmwareHardening = settings; }];
  }).config;

  hasAudit = c: lib.any (p: (p.pname or p.name or "") == "oligarchy-cpu-firmware-audit") c.environment.systemPackages;
  audit = lib.findFirst (p: (p.pname or p.name or "") == "oligarchy-cpu-firmware-audit") null enabled.environment.systemPackages;

  snapshot = c: {
    inherit (c.boot) kernelParams blacklistedKernelModules extraModprobeConfig kernelModules;
    initrdModules = c.boot.initrd.kernelModules;
    initrdPrepend = map builtins.unsafeDiscardStringContext (map toString c.boot.initrd.prepend);
    intel = c.hardware.cpu.intel.updateMicrocode;
    amd = c.hardware.cpu.amd.updateMicrocode;
    audit = hasAudit c;
    warnings = c.warnings;
  };

  failed = c: map (a: a.message) (lib.filter (a: !a.assertion) c.assertions);
  valid = c: failed c == [ ];
  has = p: c: lib.elem p c.boot.kernelParams;
  hasAll = ps: c: lib.all (p: has p c) ps;

  ucode = vendor: c: lib.any (p: lib.hasInfix vendor (builtins.unsafeDiscardStringContext (toString p))) c.boot.initrd.prepend;

  intelModules = [ "mei" "mei_me" "mei_hdcp" "mei_pxp" "mei_gsc" ];
  amdModules = [ "ccp" "ccp_crypto" "psp" ];
  same = a: b: lib.sort builtins.lessThan a == lib.sort builtins.lessThan b;

  check = name: ok: { inherit name ok; };

  # Inspect the definitions on the actual hosts without evaluating a second
  # full copy of each host. The standalone checks above compare complete
  # snapshots with and without the module.
  defaultHostChecks = map
    (name:
      let
        h = hosts.${name};
        o = h.options;
        opts = [
          o.boot.kernelParams
          o.boot.blacklistedKernelModules
          o.boot.extraModprobeConfig
          o.boot.kernelModules
          o.boot.initrd.kernelModules
          o.hardware.cpu.intel.updateMicrocode
          o.hardware.cpu.amd.updateMicrocode
          o.environment.systemPackages
          o.assertions
          o.warnings
        ];
        contributed = lib.concatMap
          (opt: lib.filter (f: lib.hasSuffix "/modules/security/cpu-firmware-hardening.nix" (toString f)) opt.files)
          opts;
      in
      check "${name}: default is disabled and contributes no configuration" (
        !h.config.custom.security.cpuFirmwareHardening.enable
        && contributed == [ ]
        && !hasAudit h.config
      ))
    [ "nixos" "nixos-asher" "nixos-generic" "nixos-intel" ];

  hostChecks = defaultHostChecks ++ map
    (name:
      let
        current = hosts.${name}.config;
        full = host name allSettings;
        mitigationParams = lib.filter (lib.hasPrefix "mitigations=") full.boot.kernelParams;
      in
      check "${name}: enabled controls coexist with existing host settings" (
        valid full
          && hasAll [ "mitigations=auto,nosmt" "iommu=force" "iommu.passthrough=0" ] full
          && lib.last mitigationParams == "mitigations=auto,nosmt"
          && lib.all (m: lib.elem m full.boot.blacklistedKernelModules) (intelModules ++ amdModules)
          && full.hardware.cpu.intel.updateMicrocode
          && full.hardware.cpu.amd.updateMicrocode
          && hasAudit full
          && ((has "intel_iommu=on" full) == (current.custom.platform.cpu == "intel" || current.custom.platform.gpu == "auto"))
      ))
    [ "nixos-asher" "nixos-generic" "nixos-intel" ]
    ++ [
    (
      let
        off = host "nixos-asher" {
          enable = true;
          microcode = {
            intel = false;
            amd = false;
            disableLoader = true;
          };
        };
      in
      check "nixos-asher: explicit microcode opt-out overrides existing microcode settings" (
        valid off
          && !off.hardware.cpu.intel.updateMicrocode
          && !off.hardware.cpu.amd.updateMicrocode
          && has "dis_ucode_ldr" off
          && !(ucode "intel-ucode.img" off)
          && !(ucode "amd-ucode.img" off)
      )
    )
  ];

  checks = [
    (check "default enable is false" (!disabled.custom.security.cpuFirmwareHardening.enable))
    (check "disabled module is a no-op" (snapshot disabled == snapshot base))
    (check "disabled module ignores its sub-options" (snapshot disabledSettings == snapshot base))
    (check "enabled defaults keep both vendors' microcode and install the audit command" (
      valid enabled
        && enabled.hardware.cpu.intel.updateMicrocode
        && enabled.hardware.cpu.amd.updateMicrocode
        && ucode "intel-ucode.img" enabled
        && ucode "amd-ucode.img" enabled
        && hasAudit enabled
        && enabled.boot.kernelParams == base.boot.kernelParams
        && enabled.boot.blacklistedKernelModules == base.boot.blacklistedKernelModules
        && enabled.boot.extraModprobeConfig == base.boot.extraModprobeConfig
    ))
    (check "Intel blacklist is independent" (
      valid intel
        && same (lib.subtractLists base.boot.blacklistedKernelModules intel.boot.blacklistedKernelModules) intelModules
        && has ("module_blacklist=" + lib.concatStringsSep "," intelModules) intel
        && lib.all (m: lib.hasInfix ("blacklist " + m) intel.environment.etc."modprobe.d/nixos.conf".text) intelModules
        && lib.all (m: lib.hasInfix ("install " + m + " ") intel.boot.extraModprobeConfig) intelModules
    ))
    (check "AMD blacklist is independent and warns about side effects" (
      valid amd
        && same (lib.subtractLists base.boot.blacklistedKernelModules amd.boot.blacklistedKernelModules) amdModules
        && has ("module_blacklist=" + lib.concatStringsSep "," amdModules) amd
        && lib.all (m: lib.hasInfix ("install " + m + " ") amd.boot.extraModprobeConfig) amdModules
        && lib.any (w: lib.hasInfix "AMD PSP itself continues to run" w) amd.warnings
    ))
    (check "combined hardening sets kernel parameters" (
      valid all
        && hasAll [
        "mitigations=auto,nosmt"
        "intel_iommu=on"
        "iommu=force"
        "iommu.passthrough=0"
        ("module_blacklist=" + lib.concatStringsSep "," (intelModules ++ amdModules))
      ]
        all
        && !(has "dis_ucode_ldr" all)
    ))
    (check "explicit microcode opt-out removes initrd microcode and warns" (
      valid optOut
        && !optOut.hardware.cpu.intel.updateMicrocode
        && !optOut.hardware.cpu.amd.updateMicrocode
        && !(ucode "intel-ucode.img" optOut)
        && !(ucode "amd-ucode.img" optOut)
        && has "dis_ucode_ldr" optOut
        && lib.any (w: lib.hasInfix "does NOT remove" w) optOut.warnings
    ))
    (check "disabling one vendor leaves the other vendor's microcode enabled" (
      valid intelOnlyOff
        && !intelOnlyOff.hardware.cpu.intel.updateMicrocode
        && intelOnlyOff.hardware.cpu.amd.updateMicrocode
        && !(has "dis_ucode_ldr" intelOnlyOff)
    ))
    (check "disabling the loader requires opting out of both vendors" (!valid invalidLoader))
    (check "conflicting IOMMU parameters fail evaluation" (
      !valid (conflict { boot.kernelParams = [ "iommu=pt" ]; })
        && !valid (conflict { boot.kernelParams = [ "intel_iommu=off" ]; })
        && !valid (conflict { boot.kernelParams = [ "iommu.passthrough=1" ]; })
    ))
    (check "conflicting mitigation parameters fail evaluation" (
      !valid (conflict { boot.kernelParams = [ "mitigations=off" ]; })
    ))
    (check "explicit loading of a blacklisted module fails evaluation" (
      !valid (conflict { boot.kernelModules = [ "mei-me" ]; })
        && !valid (conflict { boot.initrd.kernelModules = [ "ccp" ]; })
    ))
    (check "another kernel module blacklist fails evaluation" (
      !valid (conflict { boot.kernelParams = [ "module_blacklist=usb_storage" ]; })
    ))
    (check "non-x86 hosts remain unaffected unless the module is enabled" (
      valid armDisabled && !hasAudit armDisabled && !valid armEnabled
    ))
    (check "nixos-asahi keeps the module disabled" (
      !hosts.nixos-asahi.config.custom.security.cpuFirmwareHardening.enable
        && !hasAudit hosts.nixos-asahi.config
    ))
  ] ++ hostChecks;

  failures = lib.filter (x: !x.ok) checks;
  report = lib.concatMapStringsSep "\n" (x: (if x.ok then "PASS: " else "FAIL: ") + x.name) checks;
in
pkgs.runCommand "cpu-firmware-hardening-contract"
{
  inherit report;
  passAsFile = [ "report" ];
  nativeBuildInputs = [ pkgs.coreutils ];
}
  ''
        cat "$reportPath"
        echo
        ${if failures == [ ] then "" else "exit 1"}

        fixture="$TMPDIR/fixture"
        mkdir -p "$fixture/proc/sys/kernel" "$fixture/sys/devices/system/cpu/vulnerabilities" \
          "$fixture/sys/class/dmi/id" "$fixture/sys/class/iommu/dmar0" "$fixture/dev" \
          "$fixture/etc/modprobe.d" "$fixture/lib/modules/test"
        cat > "$fixture/proc/cpuinfo" <<'EOF'
    processor : 0
    vendor_id : AuthenticAMD
    model name : Test AMD CPU
    microcode : 0xa101154

    processor : 1
    vendor_id : AuthenticAMD
    model name : Test AMD CPU
    microcode : 0xa101154
    EOF
        echo test > "$fixture/proc/sys/kernel/osrelease"
        echo 'mei_me 16384 0 - Live 0x0000000000000000' > "$fixture/proc/modules"
        echo 'ccp 16384 0 - Live 0x0000000000000000' >> "$fixture/proc/modules"
        echo 'kernel/drivers/misc/mei/mei.ko' > "$fixture/lib/modules/test/modules.builtin"
        echo 'Vulnerable: test' > "$fixture/sys/devices/system/cpu/vulnerabilities/meltdown"
        echo 'Test BIOS Vendor' > "$fixture/sys/class/dmi/id/bios_vendor"
        echo 'blacklist ccp' > "$fixture/etc/modprobe.d/nixos.conf"
        echo 'mitigations=auto' > "$fixture/proc/cmdline"
        touch "$fixture/dev/mei0"
        echo 'microcode: updated early' > "$fixture/dmesg"

        OLIGARCHY_CPU_AUDIT_ROOT="$fixture" ${audit}/bin/oligarchy-cpu-firmware-audit > output
        cat output
        grep -F '2 logical CPU(s): vendor=AuthenticAMD model=Test AMD CPU microcode=0xa101154' output
        grep -F 'meltdown: Vulnerable: test' output
        grep -F 'loaded: mei_me' output
        grep -F 'loaded: ccp' output
        grep -F 'built-in: mei' output
        grep -F 'device: /dev/mei0' output
        grep -F 'blacklist ccp' output
        grep -F 'BIOS vendor: Test BIOS Vendor' output
        grep -F 'microcode: updated early' output

        rm "$fixture/dmesg"
        OLIGARCHY_CPU_AUDIT_ROOT="$fixture" ${audit}/bin/oligarchy-cpu-firmware-audit > missing
        grep -F 'kernel log unavailable' missing

        cp "$reportPath" "$out"
  ''
