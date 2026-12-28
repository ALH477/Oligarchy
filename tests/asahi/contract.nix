# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
# asahi-contract — eval-only. Guards the Apple Silicon / Asahi Linux
# (aarch64-linux) target and ARM64 live installer ISO.
#
#   nix build .#asahi-contract
{ pkgs, host, iso, isoDrvPath, installerProfiles }:

let
  lib = pkgs.lib;
  cfg = host.config;
  hostDrv = cfg.system.build.toplevel.drvPath;

  isoExtensions = lib.findFirst
    (pkg: lib.hasPrefix "calamares-oligarchy-extensions" (pkg.name or ""))
    null
    iso.environment.systemPackages;

  checks = [
    {
      name = "nixos-asahi: hostPlatform.system == aarch64-linux";
      ok = cfg.nixpkgs.hostPlatform.system == "aarch64-linux";
    }
    {
      name = "nixos-asahi: toplevel drvPath evaluates cleanly";
      ok = hostDrv != "";
    }
    {
      name = "nixos-asahi: evaluates with no failed assertion";
      ok = lib.filter (a: !a.assertion) cfg.assertions == [ ];
    }
    {
      name = "nixos-asahi: hardware.asahi.enable == true";
      ok = cfg.hardware.asahi.enable == true;
    }
    {
      name = "nixos-asahi: boot.loader.efi.canTouchEfiVariables == false";
      ok = cfg.boot.loader.efi.canTouchEfiVariables == false;
    }
    {
      name = "nixos-asahi: custom.kernel.variant == asahi";
      ok = cfg.custom.kernel.variant == "asahi";
    }
    {
      name = "nixos-asahi: boot.kernelPackages uses linux-asahi";
      ok = lib.hasInfix "asahi" (cfg.boot.kernelPackages.kernel.name or "");
    }
    {
      name = "nixos-asahi: custom.platform.{gpu,cpu} == apple and framework == false";
      ok = cfg.custom.platform.gpu == "apple"
        && cfg.custom.platform.cpu == "apple"
        && cfg.custom.platform.framework == false;
    }
    {
      name = "nixos-asahi: x86_64-only 32-bit graphics and ALSA gated off";
      ok = cfg.hardware.graphics.enable32Bit == false
        && cfg.services.pipewire.alsa.support32Bit == false;
    }
    {
      name = "nixos-asahi: boot.binfmt.emulatedSystems does not emulate aarch64-linux";
      ok = !(lib.elem "aarch64-linux" cfg.boot.binfmt.emulatedSystems);
    }
    {
      name = "asahi-iso: hostPlatform.system == aarch64-linux";
      ok = iso.nixpkgs.hostPlatform.system == "aarch64-linux";
    }
    {
      name = "asahi-iso: packages.aarch64-linux.iso drvPath evaluates cleanly";
      ok = isoDrvPath != "";
    }
    {
      name = "asahi-iso: evaluates with no failed assertion";
      ok = lib.filter (a: !a.assertion) iso.assertions == [ ];
    }
    {
      name = "asahi-iso: hardware.asahi.enable && extractPeripheralFirmware";
      ok = iso.hardware.asahi.enable == true
        && iso.hardware.asahi.extractPeripheralFirmware == true;
    }
    {
      name = "asahi-iso: boot.loader.efi.canTouchEfiVariables == false";
      ok = iso.boot.loader.efi.canTouchEfiVariables == false;
    }
    {
      name = "asahi-iso: networking.hostName == oligarchy-asahi-iso";
      ok = iso.networking.hostName == "oligarchy-asahi-iso";
    }
    {
      name = "asahi-iso: boot.initrd.allowMissingModules == true (tolerates absent x86 SATA/PATA modules)";
      ok = iso.boot.initrd.allowMissingModules == true;
    }
    {
      name = "asahi-iso: Oligarchy branding and Rule 9 bloat disabled";
      ok = iso.image.baseName == "oligarchy-asahi"
        && iso.isoImage.volumeID == "OLIGARCHY_ASAHI"
        && iso.virtualisation.docker.rootless.enable == false
        && iso.programs.obs-studio.enable == false
        && iso.programs.wireshark.enable == false
        && iso.services.printing.enable == false
        && iso.users.users.nixos.initialHashedPassword == null;
    }
    {
      name = "asahi-iso: ships Calamares extensions and offers nixos-asahi profile";
      ok = isoExtensions != null
        && lib.any (p: p.id == "nixos-asahi") installerProfiles;
    }
  ];

  failed = lib.filter (x: !x.ok) checks;
  report = lib.concatMapStringsSep "\n" (x: (if x.ok then "PASS: " else "FAIL: ") + x.name) checks;
in
pkgs.runCommand "asahi-contract" { inherit report; passAsFile = [ "report" ]; } ''
  cat "$reportPath"; echo
  echo "${toString (lib.length checks - lib.length failed)}/${toString (lib.length checks)} checks passed"
  ${if failed == [ ] then ''cp "$reportPath" $out'' else "exit 1"}
''
