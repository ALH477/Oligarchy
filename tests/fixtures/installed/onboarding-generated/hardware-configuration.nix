# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause

# Fixture: what nixos-generate-config --show-hardware-config prints for a
# generic x86_64 machine with an ext4 root and an ESP (UUIDs invented).
{ lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];
  boot.initrd.availableKernelModules = [ "nvme" "xhci_pci" "ahci" "usbhid" "uas" "sd_mod" ];
  boot.kernelModules = [ "kvm-amd" ];
  fileSystems."/" = { device = "/dev/disk/by-uuid/11111111-2222-4333-8444-555555555555"; fsType = "ext4"; };
  fileSystems."/boot" = { device = "/dev/disk/by-uuid/BEEF-1234"; fsType = "vfat"; options = [ "fmask=0077" "dmask=0077" ]; };
  swapDevices = [ ];
  networking.useDHCP = lib.mkDefault true;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
