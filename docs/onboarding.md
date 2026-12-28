<!--
SPDX-FileCopyrightText: 2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->

# Getting started with Oligarchy

This guide takes you from the installer image to a system configured for you.
After installation, a copy is at `/etc/oligarchy/onboarding.md`.
For installer internals, see [installer.md](installer.md).

Keep personal changes in one file, `/etc/nixos/hosts/installed/local.nix`.
You do not need to edit the kernel, boot loader or distribution modules to
use the desktop, add applications or turn on optional features.

## 1. Download, verify and flash the ISO

Download the image for your computer from
[GitHub Releases](https://github.com/ALH477/Oligarchy/releases), including
prereleases if there is no newer stable release.

- **Most PCs and laptops:** `oligarchy-generic-x86_64.iso` and `SHA256SUMS-x86_64.txt`.
- **Apple Silicon Mac:** follow [asahi.md](asahi.md) first, then use
  `oligarchy-asahi-aarch64.iso` and `SHA256SUMS-asahi.txt`.

Large images are split into parts. Download every part, then join them in the
download directory. On Linux, for x86_64:

```bash
cat oligarchy-generic-x86_64.iso.part0* > oligarchy-generic-x86_64.iso
sha256sum -c SHA256SUMS-x86_64.txt
```

Skip the `cat` step if the release already contains a complete `.iso`.
Every line should end in `OK`. Do not flash an image that fails verification.

You can also build the image yourself from a clone on NixOS with
`nix build .#iso`; the result is under `result/iso/`. On Windows or macOS, see
the [Docker image builder](../docker/image-builder/README.md).

**Flashing erases the whole USB drive.** List drives, identify the USB drive by
its size, and replace `/dev/sdX` with the whole drive (not a partition such as
`/dev/sdX1`):

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
sudo dd if=oligarchy-generic-x86_64.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

On Windows or macOS you can use an image writer such as balenaEtcher or
Fedora Media Writer. For macOS command-line instructions, see
[asahi.md](asahi.md).

## 2. Boot the live system and detect hardware

Restart, open your firmware's boot menu (often F12, F11, Esc or Del) and choose
the USB drive. The x86_64 image boots on UEFI and legacy BIOS. If the firmware
refuses to start it, check whether Secure Boot is enabled; see
[secure-boot-enrollment.md](secure-boot-enrollment.md).

The live session logs in automatically. If you need to log in, the live user is
`nixos` with password `nixos`. Connect to the internet: installation downloads
packages that are not on the image. Use the network menu or run `nmtui` for Wi-Fi.

Open a terminal and inspect the hardware:

```bash
oligarchy-hw-detect --no-firmware
```

It prints the CPU, GPUs and a suggested profile. Run `sudo oligarchy-hw-detect`
without `--no-firmware` if you also want to check for firmware updates; it asks
before applying any.

| Profile | Use it for |
|---|---|
| `nixos-generic` | Any other x86_64 desktop or laptop, including AMD + Nvidia and Nvidia desktops. The default; uses detected hardware. |
| `nixos` | Framework Laptop 16, AMD Ryzen 7040 |
| `nixos-fw13` | Framework Laptop 13, AMD Ryzen 7040 |
| `nixos-intel` | Intel laptop with integrated graphics only |
| `nixos-optimus` | Intel laptop with Intel + Nvidia graphics |
| `nixos-asahi` | Apple Silicon Mac, from the Asahi image |

If you are unsure, choose `nixos-generic`.

## 3. Install

**Back up anything you want to keep.** Installing to a disk can erase it.

### Graphical: Calamares

Calamares opens automatically in the live desktop; reopen it from the desktop
icon if needed.

1. Choose your language, region, time zone and keyboard.
2. On the target page, choose the profile from the previous step. Do not choose
   **Plain NixOS** unless you want NixOS without Oligarchy.
3. Choose the disk and whether to encrypt it.
4. Create your user account and set a host name.
5. Review the summary, start the installation, then reboot and remove the USB drive.

### Terminal: oligarchy-install

The terminal installer does **not** partition or format disks. Prepare and mount
the target yourself first. The following example erases `/dev/nvme0n1` and sets
up a UEFI system; replace the disk with your own after checking `lsblk`.

```bash
lsblk
sudo parted /dev/nvme0n1 -- mklabel gpt
sudo parted /dev/nvme0n1 -- mkpart ESP fat32 1MiB 1GiB
sudo parted /dev/nvme0n1 -- set 1 esp on
sudo parted /dev/nvme0n1 -- mkpart root ext4 1GiB 100%
sudo mkfs.fat -F 32 -n boot /dev/nvme0n1p1
sudo mkfs.ext4 -L nixos /dev/nvme0n1p2
sudo mount /dev/disk/by-label/nixos /mnt
sudo mkdir -p /mnt/boot
sudo mount /dev/disk/by-label/boot /mnt/boot
```

For an encrypted installation, Calamares is the simplest route. See the
[NixOS manual](https://nixos.org/manual/nixos/stable/#sec-installation) for
other layouts.

Preview your settings, then install. Replace the example values with yours:

```bash
oligarchy-install --profile nixos-generic --user maria --full-name "Maria Example" \
  --hostname werkbank --timezone Europe/Berlin \
  --locale de_DE.UTF-8 --keyboard de:nodeadkeys --dry-run

sudo oligarchy-install --profile nixos-generic --user maria --full-name "Maria Example" \
  --hostname werkbank --timezone Europe/Berlin \
  --locale de_DE.UTF-8 --keyboard de:nodeadkeys
```

Only `--profile` and `--user` are required. The terminal installer needs a
`Region/City` time zone; for UTC, use `Etc/UTC` or change the time zone after
installing. On legacy BIOS, add `--boot-device /dev/sdX` and create a small BIOS
boot partition. The installer asks for your password at the end. Then run
`sudo reboot` and remove the USB drive.

## 4. First login and personal settings

Log in with the account you created. In Hyprland, **Super + Enter** opens a
terminal, **Super + Space** opens the application launcher, and **Super + D**
opens the Control Center.

Your configuration lives in `/etc/nixos`:

| File | Contents |
|---|---|
| `/etc/nixos/hosts/installed/install.json` | Profile and answers from installation |
| `/etc/nixos/hosts/installed/hardware-configuration.nix` | Disks and hardware scan |
| `/etc/nixos/hosts/installed/platform.json` | Detected CPU and GPU; used by `nixos-generic` |
| `/etc/nixos/hosts/installed/local.nix` | Your changes |

Create a commented personal settings file (existing ISO installs do not have
one yet):

```bash
sudo oligarchy-new-host --flake /etc/nixos --init-local
sudo nano /etc/nixos/hosts/installed/local.nix
```

Put settings inside the braces. For example:

```nix
{ pkgs, ... }:
{
  networking.hostName = "werkbank";

  custom.user.fullName = "Maria Example";
  custom.user.email = "maria@example.com";   # used by Git

  custom.locale.timeZone = "Europe/Berlin";  # timedatectl list-timezones
  custom.locale.language = "de-DE";
  custom.locale.glibcLocale = "de_DE.UTF-8";
  custom.locale.keyboard.layout = "de";
  custom.locale.keyboard.variant = "nodeadkeys";

  # Your own SSH public key, if you want key-based login.
  # custom.user.sshAuthorizedKeys = [ "ssh-ed25519 AAAA... maria@example.com" ];

  environment.systemPackages = with pkgs; [ htop ];
}
```

These settings override what you chose during installation. Delete any line you
do not want to change. The installer leaves the Git email unset, so set your own
before committing. Never put passwords or private keys in this file.

Changing `custom.user.name` creates a different account; it does not rename the
existing user or move its home directory. Keep the account you installed with
unless you are prepared to migrate your files.

### GPU profile

`nixos-generic` detects the GPU automatically. To override it, set
`custom.platform.gpu` in `local.nix` to one of `amd`, `intel`, `nvidia`,
`nvidia-optimus`, `amd-nvidia` or `auto` (basic graphics). Apple Silicon uses
`apple`.

For a hybrid Nvidia laptop, include the bus IDs printed by
`oligarchy-hw-detect --no-firmware`:

```nix
custom.platform.gpu = "nvidia-optimus";
custom.platform.nvidia.intelBusId = "PCI:0:2:0";
custom.platform.nvidia.nvidiaBusId = "PCI:1:0:0";
```

For AMD + Nvidia, use `"amd-nvidia"` with `custom.platform.nvidia.amdgpuBusId`
instead of `intelBusId`. After replacing hardware, refresh the detected settings:

```bash
sudo oligarchy-hw-detect --write-platform /etc/nixos/hosts/installed/platform.json
```

## 5. Enable optional features

Add the features you want to the same `local.nix`. They are off by default.

```nix
# DeMoD desktop applications: TERMINUS, Mixer and DSP Studio
custom.demod.enable = true;
custom.demod.engine = "local";

# Screensaver under Hyprland; timeout is in seconds
custom.screensaver.enable = true;
custom.screensaver.timeout = 420;
```

The default screensaver build targets x86-64 CPUs with AVX2. On an older x86-64
CPU, also set `custom.screensaver.cflags = [ ];`.

### IP blocklists

IP blocklists use `networking.firewall.blocklists` (there is no
`custom.security.ipBlocklists` option). By default every feed must have a
SHA-256 pin, so enabling it without pins fails the build.

To try it, start with logging only and fetch the feeds once:

```nix
networking.firewall.blocklists = {
  enable = true;
  dryRun = true;
  pinFeeds = false;
};
```

Rebuild, then record the hashes of the downloaded feeds:

```bash
sudo systemctl start oligarchy-blocklists-update.service
sha256sum /var/lib/oligarchy-blocklists/cache/*.txt
```

Add each hash to the same block, using the file name without `.txt` as the key,
and turn pinning back on:

```nix
networking.firewall.blocklists = {
  enable = true;
  dryRun = true;
  pinFeeds = true;
  pins = {
    ipsum-L3 = "<sha256 of ipsum-L3.txt>";
    spamhaus-drop-v4 = "<sha256 of spamhaus-drop-v4.txt>";
    spamhaus-drop-v6 = "<sha256 of spamhaus-drop-v6.txt>";
    blocklist-de = "<sha256 of blocklist-de.txt>";
    cins = "<sha256 of cins.txt>";
  };
};
```

Rebuild again. When the logs look right, set `dryRun = false` to block traffic.
Feeds change upstream; update the pins when you want to accept new content.
See [security-hardening.md](security-hardening.md) for details.

## 6. Check and apply your changes

```bash
oligarchy-doctor --flake /etc/nixos
sudo nixos-rebuild dry-build --flake /etc/nixos#installed
sudo nixos-rebuild switch --flake /etc/nixos#installed
```

`oligarchy-doctor --eval` also evaluates the full configuration.
No `--impure` flag is needed for `#installed`.

If your configuration is a Git checkout, Nix only sees files tracked by Git.
Run `sudo git -C /etc/nixos add hosts/installed` after creating a new file there
(or `git add hosts/installed` as your own user in your own clone).

If a rebuild causes problems, choose an earlier generation in the boot menu, or
run `sudo nixos-rebuild switch --rollback`.

## Already running NixOS

You can switch an existing NixOS machine without reinstalling. Back up your
current configuration, then clone Oligarchy and generate a host from the
running system:

```bash
git clone https://github.com/ALH477/Oligarchy.git ~/Oligarchy
cd ~/Oligarchy
sudo python3 installer/onboarding.py new-host --interactive --dry-run
sudo python3 installer/onboarding.py new-host --interactive
git add hosts/installed
python3 installer/onboarding.py doctor --flake .
sudo nixos-rebuild test --flake ~/Oligarchy#installed
```

The helper never overwrites an existing `hosts/installed`. It detects the
profile, disks, time zone and locale, and writes the same layout as the
installer. For scripted use:

```bash
sudo nix run .#oligarchy-new-host -- \
  --flake ~/Oligarchy --user maria --hostname werkbank \
  --timezone Europe/Berlin --email maria@example.com
```

Use the same user name as your existing account to keep that account and its
files. If you choose a new user, set its password with `sudo passwd <name>`.
On legacy BIOS, add `--boot-device /dev/sdX`. The helper does not carry over
encrypted swap or an encrypted BIOS `/boot`; review the generated files before
switching such a system.

`nixos-rebuild test` activates the system until the next reboot. When you are
satisfied, run `sudo nixos-rebuild switch --flake ~/Oligarchy#installed`.
Use `--flake ~/Oligarchy` with the helper whenever you are not in that directory.
After the switch, `oligarchy-new-host` and `oligarchy-doctor` are installed commands.

If your existing NixOS has flakes disabled, prefix Nix commands with
`nix --extra-experimental-features 'nix-command flakes' ...`, or use the
`python3` commands above.

## Updating Oligarchy

The ISO copies Oligarchy to `/etc/nixos`; that directory is **not** a Git
checkout, so `git pull` does not work there. To move to a newer revision while
keeping your machine's settings:

```bash
git clone https://github.com/ALH477/Oligarchy.git ~/Oligarchy-new
sudo cp -a /etc/nixos/hosts/installed ~/Oligarchy-new/hosts/
git -C ~/Oligarchy-new add hosts/installed
sudo python3 ~/Oligarchy-new/installer/onboarding.py doctor --flake ~/Oligarchy-new --eval
sudo nixos-rebuild switch --flake ~/Oligarchy-new#installed
```

Copy back any other files you changed in `/etc/nixos` before switching.
To keep using `/etc/nixos` afterwards, swap the directories and retain the old
one as a backup:

```bash
sudo mv /etc/nixos /etc/nixos.backup
sudo mv ~/Oligarchy-new /etc/nixos
```

Make sure `/etc/nixos.backup` does not already exist. If you prefer to keep your
configuration in your home directory, continue rebuilding from that directory.
