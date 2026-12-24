# platform-contract — eval-only. The hardware targets keep the platform
# profile they are supposed to have: the new nixos-generic target is
# hardware-neutral (no Framework tweaks, no vendor GPU stack, no Framework 16
# PCI ids or ROCm override), and the five existing targets still resolve the
# framework / gpu / cpu values they had before it was added.
#
# Reads option values off six host evaluations, so this lives in
# legacyPackages, like installer-contract: `nix flake check` never pays for it.
#
#   nix build .#platform-contract
{ pkgs, hosts }:

let
  lib = pkgs.lib;
  p = name: hosts.${name}.config.custom.platform;
  c = name: hosts.${name}.config;

  generic = p "nixos-generic";

  existing = [
    {
      host = "nixos";
      framework = true;
      gpu = "amd";
      cpu = "amd";
    }
    {
      host = "nixos-fw13";
      framework = true;
      gpu = "amd";
      cpu = "amd";
    }
    {
      host = "nixos-intel";
      framework = false;
      gpu = "intel";
      cpu = "intel";
    }
    {
      host = "nixos-optimus";
      framework = false;
      gpu = "nvidia-optimus";
      cpu = "intel";
    }
    {
      host = "builder";
      framework = false;
      gpu = "amd";
      cpu = "amd";
    }
  ];

  checks = [
    # ── nixos-generic is hardware-neutral ─────────────────────────────────
    {
      name = "nixos-generic: custom.platform.framework == false";
      ok = generic.framework == false;
    }
    {
      name = "nixos-generic: custom.platform.gpu == \"auto\"";
      ok = generic.gpu == "auto";
    }
    {
      name = "nixos-generic: custom.platform.dgpuPciId == null (no Framework 16 dGPU id)";
      ok = generic.dgpuPciId == null;
    }
    {
      name = "nixos-generic: custom.platform.rocmGfxOverride == null (ROCm auto-detects)";
      ok = generic.rocmGfxOverride == null;
    }
    {
      name = "nixos-generic: hardware.fw-fanctrl.enable == false";
      ok = (c "nixos-generic").hardware.fw-fanctrl.enable == false;
    }
    {
      name = "nixos-generic: no usbcore.autosuspend=-1 in boot.kernelParams";
      ok = !(lib.elem "usbcore.autosuspend=-1" (c "nixos-generic").boot.kernelParams);
    }
    {
      name = "nixos-generic: initrd can boot SATA drives (ahci)";
      ok = lib.elem "ahci" (c "nixos-generic").boot.initrd.availableKernelModules;
    }
    {
      name = "nixos-generic: no board-specific nixos-hardware module (host name is the target's)";
      ok = (c "nixos-generic").networking.hostName == "nixos-generic";
    }
    {
      name = "nixos-generic: no framework-tool in environment.systemPackages";
      ok = !(lib.any (pkg: (pkg.pname or pkg.name or "") == "framework-tool") (c "nixos-generic").environment.systemPackages);
    }
    {
      name = "nixos-generic: no Framework 32ac udev rule";
      ok = !(lib.hasInfix ''ATTR{idVendor}=="32ac"'' (c "nixos-generic").services.udev.extraRules);
    }
    {
      name = "nixos-generic: no pcie_aspm=off or threadirqs in boot.kernelParams";
      ok = !(lib.elem "pcie_aspm=off" (c "nixos-generic").boot.kernelParams)
        && !(lib.elem "threadirqs" (c "nixos-generic").boot.kernelParams);
    }
    {
      name = "nixos-generic: no fixed 32 GiB /swapfile in swapDevices";
      ok = (c "nixos-generic").swapDevices == [ ];
    }
    {
      name = "nixos-generic: services.fprintd.enable == false";
      ok = (c "nixos-generic").services.fprintd.enable == false;
    }
    {
      name = "nixos-generic: logind HandleLidSwitch == \"suspend\"";
      ok = (c "nixos-generic").services.logind.settings.Login.HandleLidSwitch == "suspend";
    }
    {
      name = "nixos-generic: boot-intro resolution == \"1920x1080\"";
      ok = (c "nixos-generic").services.boot-intro.resolution == "1920x1080";
    }
    {
      name = "nixos-generic evaluates with no failed assertion";
      ok = lib.filter (a: !a.assertion) (c "nixos-generic").assertions == [ ];
    }

    # ── anti-vacuity: the Framework 16 still carries its Framework tweaks ──
    {
      name = "anti-vacuity: nixos still enables fw-fanctrl and usbcore.autosuspend=-1";
      ok = (c "nixos").hardware.fw-fanctrl.enable
        && lib.elem "usbcore.autosuspend=-1" (c "nixos").boot.kernelParams;
    }
    {
      name = "anti-vacuity: nixos keeps framework-tool, 32ac udev rule, pcie_aspm=off, threadirqs, 32 GiB swapfile, fprintd, lid ignore, 2560x1600";
      ok = lib.any (pkg: (pkg.pname or pkg.name or "") == "framework-tool") (c "nixos").environment.systemPackages
        && lib.hasInfix ''ATTR{idVendor}=="32ac"'' (c "nixos").services.udev.extraRules
        && lib.elem "pcie_aspm=off" (c "nixos").boot.kernelParams
        && lib.elem "threadirqs" (c "nixos").boot.kernelParams
        && lib.any (s: (s.device or "") == "/swapfile" && (s.size or 0) == 32768) (c "nixos").swapDevices
        && (c "nixos").services.fprintd.enable == true
        && (c "nixos").services.logind.settings.Login.HandleLidSwitch == "ignore"
        && (c "nixos").services.boot-intro.resolution == "2560x1600";
    }
  ] ++ lib.concatMap
    (e: [
      {
        name = "${e.host}: framework == ${lib.boolToString e.framework}, gpu == \"${e.gpu}\", cpu == \"${e.cpu}\"";
        ok = (p e.host).framework == e.framework && (p e.host).gpu == e.gpu && (p e.host).cpu == e.cpu;
      }
    ])
    existing;

  failed = lib.filter (x: !x.ok) checks;
  report = lib.concatMapStringsSep "\n" (x: (if x.ok then "PASS: " else "FAIL: ") + x.name) checks;
in
pkgs.runCommand "platform-contract" { inherit report; passAsFile = [ "report" ]; } ''
  cat "$reportPath"; echo
  echo "${toString (lib.length checks - lib.length failed)}/${toString (lib.length checks)} checks passed"
  ${if failed == [ ] then ''cp "$reportPath" $out'' else "exit 1"}
''
