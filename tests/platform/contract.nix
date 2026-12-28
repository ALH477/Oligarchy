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
{ pkgs, nixpkgs, hosts, iso, nixosModule }:

let
  lib = pkgs.lib;
  p = name: hosts.${name}.config.custom.platform;
  c = name: hosts.${name}.config;

  generic = p "nixos-generic";

  # The Calamares extensions the live ISO ships, and the job configuration
  # they carry (distroinstall.conf is JSON, which is YAML).
  isoExtensions = lib.findFirst
    (pkg: lib.hasPrefix "calamares-oligarchy-extensions" (pkg.name or ""))
    null
    iso.environment.systemPackages;
  isoJobConf =
    if isoExtensions == null then { }
    else
      builtins.fromJSON (builtins.unsafeDiscardStringContext
        (builtins.readFile "${isoExtensions}/etc/calamares/modules/distroinstall.conf"));
  # oligarchy-hw-detect as the ISO ships it, so the hook's store path is
  # compared with the ISO's own copy rather than a path spelled out here.
  isoHwDetect = lib.findFirst
    (pkg: (pkg.name or "") == "oligarchy-hw-detect")
    null
    iso.environment.systemPackages;

  # nixosModules.default as a foreign flake would import it: no specialArgs,
  # only a root filesystem and a boot loader stub.
  downstream = nixpkgs.lib.nixosSystem {
    system = pkgs.stdenv.hostPlatform.system;
    modules = [
      nixosModule
      {
        fileSystems."/" = {
          device = "none";
          fsType = "tmpfs";
        };
        boot.loader.grub.device = "nodev";
      }
    ];
  };
  downstreamDrv = downstream.config.system.build.toplevel.drvPath;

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
    existing
  ++ [
    # ── the live ISO is hardware-neutral ──────────────────────────────────
    {
      name = "iso: custom.platform.framework == false";
      ok = iso.custom.platform.framework == false;
    }
    {
      name = "iso: custom.platform.gpu == \"auto\" (modesetting only, no vendor stack)";
      ok = iso.custom.platform.gpu == "auto";
    }
    {
      name = "iso: no Framework 16 dGPU PCI id or ROCm gfx override";
      ok = iso.custom.platform.dgpuPciId == null && iso.custom.platform.rocmGfxOverride == null
        && iso.custom.platform.hasDgpu == false;
    }
    {
      name = "iso: no fw-fanctrl, Framework udev rule, framework-tool, usbcore.autosuspend=-1";
      ok = iso.hardware.fw-fanctrl.enable == false
        && !(lib.hasInfix ''ATTR{idVendor}=="32ac"'' iso.services.udev.extraRules)
        && !(lib.any (pkg: (pkg.pname or pkg.name or "") == "framework-tool") iso.environment.systemPackages)
        && !(lib.elem "usbcore.autosuspend=-1" iso.boot.kernelParams);
    }
    {
      name = "iso: initrd can boot SATA drives (ahci) and loads both KVM modules";
      ok = lib.elem "ahci" iso.boot.initrd.availableKernelModules
        && lib.elem "kvm-amd" iso.boot.kernelModules
        && lib.elem "kvm-intel" iso.boot.kernelModules;
    }
    {
      name = "iso: early microcode for both AMD and Intel CPUs";
      ok = iso.hardware.cpu.amd.updateMicrocode && iso.hardware.cpu.intel.updateMicrocode;
    }
    {
      name = "iso evaluates with no failed assertion";
      ok = lib.filter (a: !a.assertion) iso.assertions == [ ];
    }
    {
      name = "iso: Oligarchy branding, Rule 9 bloat disabled, iw + MOTD present, no dual-password warning";
      ok = iso.image.baseName == "oligarchy"
        && iso.isoImage.volumeID == "OLIGARCHY_X86_64"
        && iso.virtualisation.docker.rootless.enable == false
        && iso.programs.obs-studio.enable == false
        && iso.programs.wireshark.enable == false
        && iso.services.printing.enable == false
        && iso.users.users.nixos.initialHashedPassword == null
        && lib.any (pkg: (pkg.pname or pkg.name or "") == "iw") iso.environment.systemPackages
        && lib.hasInfix "oligarchy-install" iso.users.motd;
    }
    {
      name = "nixos-intel and nixos-optimus initrds can boot SATA drives (ahci)";
      ok = lib.elem "ahci" (c "nixos-intel").boot.initrd.availableKernelModules
        && lib.elem "ahci" (c "nixos-optimus").boot.initrd.availableKernelModules;
    }

    # ── the ISO's graphical installer runs the platform-detect hook ──────
    {
      name = "iso: distroinstall.conf runs oligarchy-hw-detect --write-platform {installedDir}/platform.json as prepareHook";
      ok = isoExtensions != null
        && (isoJobConf.prepareHook or null) == [
        "${isoHwDetect}/bin/oligarchy-hw-detect"
        "--write-platform"
        "{installedDir}/platform.json"
      ];
    }

    # ── nixosModules.default works for a downstream flake ─────────────────
    {
      name = "nixosModules.default evaluates in a minimal nixosSystem (stub root, GRUB nodev) with no failed assertion";
      ok = downstreamDrv != "" && lib.filter (a: !a.assertion) downstream.config.assertions == [ ];
    }
    {
      name = "nixosModules.default brings the Oligarchy stack (custom.platform, lanzaboote, Home Manager) and no Framework hardware file";
      ok = downstream.options ? custom && downstream.options.custom ? platform
        && downstream.options.boot ? lanzaboote
        && downstream.options ? home-manager
        && downstream.config.fileSystems."/".fsType == "tmpfs";
    }
  ];

  failed = lib.filter (x: !x.ok) checks;
  report = lib.concatMapStringsSep "\n" (x: (if x.ok then "PASS: " else "FAIL: ") + x.name) checks;
in
pkgs.runCommand "platform-contract" { inherit report; passAsFile = [ "report" ]; } ''
  cat "$reportPath"; echo
  echo "${toString (lib.length checks - lib.length failed)}/${toString (lib.length checks)} checks passed"
  ${if failed == [ ] then ''cp "$reportPath" $out'' else "exit 1"}
''
