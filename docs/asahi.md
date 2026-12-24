<!--
SPDX-FileCopyrightText: 2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->

# Oligarchy on Apple Silicon (Asahi Linux / `aarch64-linux`)

Oligarchy ships a native `aarch64-linux` Apple Silicon target (`nixos-asahi`) and live installer ISO (`packages.aarch64-linux.iso`) powered by [`tpwrules/nixos-apple-silicon`](https://github.com/tpwrules/nixos-apple-silicon).

Apple Silicon Macs (M1 / M2 / M3) cannot boot a Linux USB directly from Apple's stock firmware — they require a two-step install flow:

---

## Step 1 — Install the Asahi UEFI stub from macOS

Boot into macOS, open Terminal, and run the official Asahi Linux installer:

```sh
curl https://alx.sh | sh
```

When prompted for an OS to install, choose:

- **UEFI environment only (m1n1 + U-Boot + ESP)**

This shrinks your macOS APFS container safely (leaving macOS intact), installs `m1n1` + U-Boot as a bootable macOS volume, and extracts your Mac's proprietary peripheral firmware (Wi-Fi, Bluetooth, display, audio) into the new EFI System Partition (ESP).

---

## Step 2 — Flash and boot the Oligarchy ARM64 Asahi ISO

### Download (or build) the ISO

- **Prebuilt release ISO**: download `oligarchy-asahi-aarch64.iso` (or its `.part.*` chunks + `SHA256SUMS-asahi.txt`) from [GitHub Releases](https://github.com/ALH477/Oligarchy/releases).
  If the release is split into chunks to fit GitHub's 2 GiB per-asset limit, reassemble and verify it first:
  ```sh
  cat oligarchy-asahi-aarch64.iso.part.* > oligarchy-asahi-aarch64.iso
  sha256sum -c SHA256SUMS-asahi.txt
  ```
- **Build natively on ARM64 Linux**:
  ```sh
  nix build .#packages.aarch64-linux.iso
  ```
  Or trigger the native `ubuntu-24.04-arm` GitHub Actions workflow (`.github/workflows/release-asahi-iso.yml`) via `workflow_dispatch`.

### Flash to USB

On macOS (replace `/dev/diskN` with your USB drive from `diskutil list`):

```sh
diskutil unmountDisk /dev/diskN
sudo dd if=oligarchy-asahi-aarch64.iso of=/dev/rdiskN bs=4m status=progress
diskutil eject /dev/diskN
```

On Linux:

```sh
sudo dd if=oligarchy-asahi-aarch64.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

### Boot and install

1. Shut down the Mac, plug in the USB drive, then **press and hold the power button** until *"Loading startup options"* appears.
2. Select the **Asahi UEFI** boot volume created in Step 1. U-Boot will automatically detect and boot the Oligarchy ARM64 USB installer.
3. On boot, `nixos-apple-silicon`'s initrd automatically extracts your Mac's peripheral firmware from the Asahi ESP so Wi-Fi, Bluetooth, and display work in the live session.
4. Launch the **Oligarchy Calamares installer** (default target: `nixos-asahi`) — or run the TTY installer:
   ```sh
   sudo oligarchy-install --profile nixos-asahi --user <your-username> --hostname <your-hostname>
   ```
5. Reboot into Oligarchy!

---

## Post-install notes

- **Rebuilding after install**:
  ```sh
  sudo nixos-rebuild switch --flake /etc/nixos#installed
  ```
- **EFI NVRAM**: Apple Silicon U-Boot does not support runtime EFI variable writes, so `nixos-asahi` sets `boot.loader.efi.canTouchEfiVariables = false`.
- **Kernel & GPU**: `nixos-asahi` sets `custom.kernel.variant = "asahi"` (handing `boot.kernelPackages` to `linux-asahi`) and `custom.platform.{gpu,cpu} = "apple"`.
- **Apple Video Decoder (AVD)**: `hardware.asahi.avd.enable` defaults to `false` while Oligarchy's core `nixpkgs` tracks `nixos-25.11` (the `avd-fw` package landed in `nixpkgs-unstable` after 25.11 branched). Once `nixpkgs` moves past 25.11, flip `hardware.asahi.avd.enable = true;` in `hosts/asahi/hardware-configuration.nix` or your local override.
- **`x86_64`-only features**: 32-bit x86 graphics/ALSA libs, `gutenprintBin`, `gpu-screen-recorder`, and `chaotic-nyx` CachyOS x86 kernels are automatically gated off on `aarch64-linux`.
