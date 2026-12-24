# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
# ============================================================================
# Host hardware: Apple Silicon Mac (M1 / M2 / M3 — aarch64-linux / Asahi)
#                (nixosConfigurations.nixos-asahi)
# ============================================================================
# This is a STUB. After running the official Asahi Linux installer from macOS
# (to install m1n1 + U-Boot UEFI stub and extract Apple peripheral firmware)
# and booting the Oligarchy ARM64 Asahi ISO, regenerate the storage section
# with `nixos-generate-config` (or fill the FILL-IN markers below) and commit
# the result.
# ============================================================================

{ lib, ... }:

{
  # Apple Silicon boots via m1n1 -> U-Boot -> systemd-boot (EFI), where EFI
  # NVRAM variables cannot be written from Linux.
  boot.loader.efi.canTouchEfiVariables = false;

  # Asahi Linux support via tpwrules/nixos-apple-silicon.
  # On an installed Mac, extractPeripheralFirmware extracts Wi-Fi/BT/display
  # firmware from the macOS-created EFI System Partition (or set
  # hardware.asahi.peripheralFirmwareDirectory to a copied /boot/asahi dir).
  hardware.asahi = {
    enable = true;
    extractPeripheralFirmware = lib.mkDefault true;
    peripheralFirmwareDirectory = lib.mkDefault null;
    setupAsahiSound = lib.mkDefault true;
    # Apple Video Decoder firmware (avd-fw) landed in nixpkgs after 25.11;
    # flip to true once nixpkgs is bumped past 25.11.
    avd.enable = lib.mkDefault false;
  };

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

  swapDevices = [ ];

  networking.useDHCP = lib.mkDefault true;
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
