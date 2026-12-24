<!--
SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->
# Oligarchy Docker image builder

Build a **dedicated Oligarchy install ISO** on Windows or macOS (or Linux) with
Docker. You choose the hardware profile, host name, user name, time zone,
keyboard layout, SSH keys, DeMoD settings and extra packages in a small web
wizard at <http://127.0.0.1:8787>, or in a JSON file. The builder produces
`out/oligarchy-<profile>-<hostname>.iso` plus its SHA256 checksum.

All Linux and Nix work happens inside one `linux/amd64` container. Flashing
the USB stick stays on your computer, because Docker Desktop on Windows and
macOS cannot reliably pass raw USB drives into containers.

## How the settings reach the installed system

The installer on the ISO copies the flake source the ISO was built from to
`/etc/nixos` and installs `.#installed` from it. `mkInstalled` in
`flake.nix` reads `hosts/installed/local.nix` when it exists, and the
installer never writes that file. The builder therefore:

1. copies the Oligarchy checkout (mounted read-only at `/repo`) into a scratch
   directory inside the container, so your checkout is never modified;
2. writes the settings as `hosts/installed/local.nix` into that copy (with
   `lib.mkOverride 40`, which wins over the answers typed into the installer,
   including the installer's empty SSH key list);
3. for a profile other than `nixos-generic`, preselects it as the installer's
   default profile in that copy;
4. builds `path:<copy>#iso`, copies the ISO to `out/`, and writes
   `<name>.iso.sha256` and `<name>.json` (the configuration used) beside it.

Disk layout, encryption and the password are still chosen during installation.
The target page of the installer still lets you pick another profile.

## Before you start

- Install [Docker Desktop](https://www.docker.com/products/docker-desktop/) and start it.
- **Memory:** give Docker Desktop at least 8 GiB (Settings → Resources). Below
  6 GiB the preflight check warns, because builds can run out of memory.
- **Disk:** keep at least 20 GiB free for the Nix store and the ISOs.
- **Apple Silicon Macs:** the images are x86_64. Turn on Settings → General →
  **Use Rosetta for x86_64/amd64 emulation**.
- **Windows:** Docker Desktop with the WSL 2 backend.

The Nix store lives in the Docker named volume `oligarchy-nix-store`, on the
Linux VM's own file system. It is never bind-mounted from Windows or macOS,
whose file systems are case-insensitive and slow for the store's many small
files. The volume also caches builds, so later images only rebuild what changed.

## Start

From a clone of the repository:

| System | Start | Stop |
| --- | --- | --- |
| Windows | double-click `docker\image-builder\start-builder.bat` | `stop-builder.bat` |
| macOS | double-click `docker/image-builder/start-builder.command` | `stop-builder.command` |
| Any | `cd docker/image-builder && docker compose up --build -d` | `docker compose down` |

The launcher checks that Docker is running, builds and starts the container,
waits for `/api/health`, and opens <http://127.0.0.1:8787>. The first start
downloads the Nix base image and takes a few minutes.

`docker compose down` keeps the Nix store volume. To reclaim that disk space:
`docker volume rm oligarchy-image-builder_oligarchy-nix-store`.

The wizard is published on `127.0.0.1` only, so other machines on your network
cannot reach it.

If you copied only the `docker/image-builder` folder somewhere else, the
`../../:/repo` mount is empty and the builder clones
<https://github.com/ALH477/Oligarchy.git> (`main`) on the first build instead.

## Use the wizard

1. Check the preflight badges at the top (architecture, memory, disk, Nix, source).
2. Fill in the form. DeMoD is off unless you tick it; its engine defaults to
   **local**. For professional audio/DSP work, the isolated DSP VM is
   recommended: choose engine **remote** and tick **DSP VM**.
3. **Validate / Preview Nix** shows the generated `hosts/installed/local.nix`
   and the exact Nix command, without building.
4. **Build Image** starts the build and streams its log. **Cancel** stops it.
5. When it finishes, download the ISO from the page or take it from `out/`,
   and check the SHA256.

## Command line

```bash
cd docker/image-builder
cp config/image.example.json config/image.json   # then edit it
docker compose run --rm builder preflight
docker compose run --rm builder validate          # checks /config/image.json
docker compose run --rm builder preview
docker compose run --rm builder build
docker compose run --rm builder outputs
```

### `image.json` (schema 1)

| Key | Default | Meaning |
| --- | --- | --- |
| `schema` | `1` | Schema version. |
| `profile` | `"nixos-generic"` | `nixos-generic`, `nixos` (Framework 16), `nixos-fw13`, `nixos-intel`, `nixos-optimus`. |
| `hostname` | `"oligarchy"` | Host name of the installed system. |
| `username` | `"user"` | Primary account. |
| `timezone` | `"America/Los_Angeles"` | Time zone. |
| `keymap` | `"us"` | Keyboard layout in xkb spelling. |
| `sshAuthorizedKeys` | `[]` | SSH public keys for the account (never private keys). |
| `demod` | `{ "enable": false, "engine": "local", "dspVm": false }` | DeMoD suite, engine `local` or `remote`, and the DSP VM. |
| `extraPackages` | `[]` | nixpkgs attribute names, e.g. `"htop"`, `"kdePackages.kate"`. |
| `localNix` | `null` | Advanced: a NixOS module merged into the installed system. |

Unknown keys and values that are not plain names are rejected.

## Flash the ISO

- **Windows:** [Rufus](https://rufus.ie) or [balenaEtcher](https://etcher.balena.io).
- **macOS:** balenaEtcher, or Terminal:
  `diskutil list` (find the stick, e.g. `disk4`),
  `diskutil unmountDisk /dev/disk4`,
  `sudo dd if=out/oligarchy-nixos-generic-oligarchy.iso of=/dev/rdisk4 bs=4m status=progress`.
  Check the disk number: `dd` erases whatever it writes to.
- **Linux:** `sudo dd if=out/<image>.iso of=/dev/sdX bs=4M status=progress oflag=sync`.

Check the download first: `sha256sum -c out/<image>.iso.sha256` (macOS:
`shasum -a 256 -c`; Windows: `certutil -hashfile out\<image>.iso SHA256`).

## Files

| File | Purpose |
| --- | --- |
| `Dockerfile` | `nixos/nix:2.24.10` (digest-pinned), Nix settings for Docker Desktop, Python, jq, git. |
| `docker-compose.yml` | `linux/amd64`, `127.0.0.1:8787`, named `/nix` volume, `./config`, `./out`, read-only repo mount. |
| `preflight.sh` | Architecture, memory, disk, Nix and source checks; `--json` for the wizard. |
| `entrypoint.sh` | `serve` (default), `build`, `validate`, `preview`, `outputs`, `preflight`. |
| `builder.py` | `image.json` validation, `local.nix` generation, source seeding, build and output handling. |
| `server.py`, `ui.html` | The local web wizard (Python standard library only). |
| `start-builder.*`, `stop-builder.*` | One-click launchers for Windows and macOS. |
| `test_builder.py` | Unit tests: `python3 -m unittest discover -s docker/image-builder -v`. |

Building a full ISO takes a long time and a lot of disk space on first run,
because the Nix store starts empty and many paths have to be downloaded or built.
