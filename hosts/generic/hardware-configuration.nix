{ config, lib, pkgs, modulesPath, ... }:

# ============================================================================
# Host hardware: generic x86_64 desktop or non-Framework laptop
#                (nixosConfigurations.nixos-generic)
# ============================================================================
# New machine? Prefer the ISO installer, or run oligarchy-new-host in this
# checkout: both write hosts/installed/ and leave this stub alone.
# See docs/onboarding.md.
#
# This is a STUB. After installing on the real machine, regenerate the storage
# section with `nixos-generate-config` (or fill the FILL-IN markers below) and
# commit the result. GPU/CPU behaviour comes from custom.platform in flake.nix
# (gpu = "auto" until detection or the owner sets it; see
# hosts/installed/platform.json once the installer writes it), not from here.
#
# Unlike the laptop stubs this one includes "ahci", so machines with SATA
# drives boot from this file directly.
# ============================================================================

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot.initrd.availableKernelModules = [
    "nvme"
    "ahci"
    "xhci_pci"
    "thunderbolt"
    "usbhid"
    "uas"
    "sd_mod"
  ];
  boot.initrd.kernelModules = [ ];

  # Either CPU vendor: loading both KVM modules is harmless (only the matching
  # one initialises), as on hosts/builder.
  boot.kernelModules = [
    "kvm-amd"
    "kvm-intel"
  ];
  boot.extraModulePackages = [ ];

  # ── Filesystems — FILL IN real UUIDs (nixos-generate-config) ──────────────
  fileSystems."/" = {
    device = "/dev/disk/by-uuid/FILL-IN-ROOT-UUID";
    fsType = "ext4";
    options = [ "noatime" "nodiratime" ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/FILL-IN-BOOT-UUID";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  swapDevices = [ ]; # swapfile is configured in configuration.nix

  networking.useDHCP = lib.mkDefault true;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # Firmware for whatever hardware is present; the CPU microcode choice is
  # left to nixos-generate-config on the real machine.
  hardware.enableRedistributableFirmware = lib.mkDefault true;
}
