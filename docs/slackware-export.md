<!--
SPDX-FileCopyrightText: 2026 DeMoD LLC
SPDX-License-Identifier: BSD-3-Clause
-->

# Exporting Oligarchy packages to Slackware / Monarchy (.txz)

Oligarchy is declarative NixOS. Monarchy is its Slackware-based
counterpart: plain packages installed with `installpkg`, no Nix on the
machine. This pipeline turns an Oligarchy application into a standard
Slackware `.txz` package that installs on Slackware or Monarchy with no
Nix runtime.

The first two exports are the in-tree Exsecutor screensavers, `vexillum`
and `wygzantivm` (`modules/screensaver/`).

## Build

```bash
nix build .#vexillum-txz .#wygzantivm-txz
ls result/      # vexillum-0.1.0-x86_64-1oligarchy.txz
ls result-1/    # wygzantivm-0.1.0-x86_64-1oligarchy.txz
```

Each output is a directory containing one `.txz`. The helpers are also
exposed as flake outputs:

- `lib.mkSlackwareTxz` — `lib/mkSlackwareTxz.nix`
- `lib.mkStaticExsecutorCProgram` — `lib/mkStaticExsecutorCProgram.nix`

## Install on Slackware / Monarchy

Copy the `.txz` over, then:

```bash
sudo installpkg vexillum-0.1.0-x86_64-1oligarchy.txz
vexillum-play          # fullscreen, needs mpv; Esc or q quits
sudo removepkg vexillum
```

`upgradepkg` works as usual for a newer build. Each package installs:

| path | content |
|---|---|
| `usr/bin/<name>` | the engine, statically linked against musl |
| `usr/bin/<name>-play` | POSIX sh wrapper that feeds SOM1 requests into the engine and pipes frames to mpv |
| `usr/doc/<name>-0.1.0/README` | the 17-byte SOM1 request format and how to run it |
| `install/slack-desc` | the Slackware package description |

The engine reads one 17-byte request on stdin (`"SOM1"`, effect id,
frames to skip, frames to write, seed; the integers are little-endian
u32) and writes 160x100 rgb24 frames of 48000 bytes each. `vexillum` is
effect 13, `wygzantivm` effect 14.

## How mkSlackwareTxz works

```nix
mkSlackwareTxz = import ./lib/mkSlackwareTxz.nix { inherit pkgs; };

mkSlackwareTxz {
  pname = "hello";
  version = "1.0";
  entries = [
    { source = "${hello}/bin/hello"; dest = "usr/bin/hello"; mode = "0755"; }
  ];
  docs = [ ./README ];          # optional -> usr/doc/hello-1.0/
  doinstSh = ./doinst.sh;       # optional -> install/doinst.sh
  slackDesc = [
    "hello (short summary)"
    ""
    # ... exactly 11 lines in total, each at most 70 characters
  ];
  # arch = "x86_64"; build = "1"; tag = "oligarchy";
}
```

It produces `<pname>-<version>-<arch>-<build><tag>.txz`, by default
`-x86_64-1oligarchy`. The archive is tar.xz, every member owned by
root:root, paths relative and starting with `./`.

Before writing the archive, the builder checks the package and fails the
build if any check fails:

1. **slack-desc.** `install/slack-desc` gets Slackware's header and
   handy-ruler line, then exactly 11 lines `<pname>: <text>`. The count
   must be 11 (also asserted at evaluation) and no text may exceed 70
   characters.
2. **Relative paths.** Destinations may not be absolute or contain `.`
   or `..`.
3. **No /nix/store runtime dependency.** Every ELF file is checked for a
   `/nix/store` interpreter (`PT_INTERP`), for `/nix/store` in its
   dynamic section (`NEEDED`, `RPATH`, `RUNPATH`), and for the string
   `/nix/store` anywhere in the file. Other files are checked for the
   string too, and scripts may not name a `/nix/store` interpreter.
   A normal Nix-built dynamic binary fails here, which is intended: the
   exported binary must not need Nix.

## Why the screensavers are static musl builds

`modules/screensaver/{vexillum,wygzantivm}.nix` build two ways:

- `backend = "c"` (the module default) compiles Exsecutor's C backend
  output with the `hospes.c` host. Dynamically linked against glibc, its
  interpreter and RUNPATH are in `/nix/store`, so it cannot be exported
  as is.
- `backend = "reference"` is the freestanding fasmg build: no libc and
  no `/nix/store` references, so it could be exported directly, but it
  writes one byte per `write(2)` and runs at about 40 fps.

`lib/mkStaticExsecutorCProgram.nix` takes the C-backend package, which
keeps the C it generated in `share/<pname>/<pname>.c`, and recompiles
that C plus `hospes.c` with `pkgsStatic` (musl) and `-static`. The
result is statically linked, has no interpreter and no dynamic section,
and renders the same bytes as both other builds, at the C backend's
speed. The export builds it with no `-march`, so it runs on any x86-64.

`systemd` units have no equivalent here. A package that needs a service
should ship an `/etc/rc.d/rc.<name>` script as an entry instead.

## Exporting another package

1. Make the program free of `/nix/store` references: build it static
   (musl via `pkgsStatic`, or a freestanding build), or ship a script
   whose interpreter is `/bin/sh`.
2. Add a `<name>-txz` attribute next to `vexillum-txz` in `flake.nix`,
   calling `mkSlackwareTxz` with the files, docs and 11 description
   lines.
3. `nix build .#<name>-txz`, then inspect it:
   `tar -tvJf result/<file>.txz`.

Not handled yet: dependency metadata (`.dep` files, not used by
`installpkg` itself), and the reverse direction, Monarchy `.txz` or
SlackBuilds into Nix.

## Architectures, including riscv64

`arch` defaults to the Slackware architecture of the target platform, taken
from `pkgs.stdenv.hostPlatform`. nixpkgs reports `linuxArch = "riscv"` for
`riscv64-linux` and `linuxArch = "arm64"` for `aarch64-linux`, while
Slackware and Monarchy name those architectures `riscv64` and `aarch64`, so
the helper maps them:

| target | `linuxArch` | `uname.processor` | Slackware `arch` |
|---|---|---|---|
| `x86_64-linux` | `x86_64` | `x86_64` | `x86_64` |
| `riscv64-linux` (also `pkgsCross.riscv64`) | `riscv` | `riscv64` | `riscv64` |
| `aarch64-linux` | `arm64` | `aarch64` | `aarch64` |
| `i686-linux` | `i386` | `i686` | `i586` |

Pass `arch` explicitly to override the derived value. `meta.platforms` is
`lib.platforms.linux`, so the helper is no longer limited to `x86_64-linux`.
The build tools (`tar`, `readelf`, `patchelf`, `python3`) come from
`pkgs.buildPackages`, so a `riscv64` package can be assembled on an
`x86_64` builder without running target binaries.

### ELF architecture guard

Before packing, every staged ELF file (executables and shared libraries) is
inspected with `readelf -h`. Its `Machine:` field must match the package
architecture: `RISC-V` for `riscv64`, `Advanced Micro Devices X86-64` for
`x86_64`, `AArch64` for `aarch64`, `Intel 80386` for `i586`. The build fails
if any ELF is for another architecture, if the package mixes architectures
(for example a build-host tool that leaked into a `riscv64` closure), or if
a `noarch` package contains an ELF. This runs in both modes, before the
`/nix/store` gate.

## Relocation mode

Static musl builds suit small freestanding programs such as the
screensavers. Larger dynamically linked programs, such as the DeMoD suite,
are exported with relocation mode, which follows Monarchy's
`scripts/monarchy-nix2txz.sh` (ALH477/Monarchy `abb89e0`, documented in its
`docs/NIX2TXZ.md`). The default mode is unchanged: `relocate` defaults to
`false`, and `vexillum-txz` and `wygzantivm-txz` still use static entries.

```nix
mkSlackwareTxz = import ./lib/mkSlackwareTxz.nix { inherit pkgs; };

mkSlackwareTxz {
  pname = "hello";
  version = "2.12.1";
  relocate = true;
  package = pkgs.hello;          # primary store path
  # prefix = "/opt/hello";       # default
  # closure = [ ... ];           # default: runtime closure of package
  slackDesc = [ "hello (short summary)" "" /* ... 11 lines */ ];
}
```

For `riscv64`, call the helper with the cross package set and pass the
cross-built derivation:

```nix
pkgsRiscv = pkgs.pkgsCross.riscv64;
mk = import ./lib/mkSlackwareTxz.nix { pkgs = pkgsRiscv; };
```

What relocation does (`lib/relocateSlackwareClosure.sh`):

1. Copies `bin/`, `libexec/`, `share/` and `etc/` of `package` into
   `<prefix>` (default `/opt/<pname>`), dropping `share/doc`, `share/man`,
   `share/info`, `share/gtk-doc` and `include/` unless `pruneDev = false`.
2. Auto-stages secondary-store binaries that staged wrapper scripts call
   (`/nix/store/<hash>-<name>/bin/<prog>`) into `<prefix>/bin`. They stay
   internal and are not exposed in `/usr/bin`. `keepAllBins = true` stages
   `bin/` from every closure path instead.
3. Bundles `*.so*` from `lib`, `lib64`, and the cross triple directories
   `*-linux-*/lib` and `*-linux-*/lib64` of every closure path into
   `<prefix>/lib`, so `libstdc++` and the loader are included. Plugin
   directories `spa-0.2`, `pipewire-0.3`, `jack`, `lua` and `gconv` are
   copied whole. Library symlinks into the store are pointed at the bundled
   copy.
4. Runs `pkgs.buildPackages.patchelf`. Executables get the interpreter
   `<prefix>/lib/<loader>`: the bundled `ld-linux*.so.*` or `ld-musl-*.so.*`,
   otherwise `ld-linux-riscv64-lp64d.so.1`, `ld-linux-x86-64.so.2` or
   `ld-linux-aarch64.so.1` for the architecture. `RPATH` becomes
   `$ORIGIN/../lib` for `bin/` and `libexec/`, `$ORIGIN` for libraries
   directly in `lib/`, `$ORIGIN/..` or `$ORIGIN/../..` for deeper library
   directories, and `<prefix>/lib` elsewhere.
5. Rewrites scripts: a `/nix/store/.../bin/sh` shebang becomes `#!/bin/sh`,
   `bash` becomes `#!/usr/bin/env bash`, and other store interpreters become
   `#!/usr/bin/env <tool>`. Other `/nix/store/<hash>-<name>` strings in text
   files become `<prefix>`.
6. Scrubs `/nix/store/<hash>-<name>` strings left inside ELF files in place.
   Each match is replaced by `<prefix>` padded with `/` to exactly the
   original byte length, the same rule as `monarchy-nix2txz.sh`, so string
   lengths and file offsets do not change. `<prefix>` must be shorter than
   the store path (at least 44 bytes); otherwise the string stays and the
   `/nix/store` gate fails the build. The scrub runs before that gate.
7. Creates `/usr/bin/<exe>` for each primary binary. If `<prefix>/lib`
   contains `spa-0.2`, `pipewire-0.3`, `jack` or `gconv`, or `<prefix>` has
   `share/lua/<ver>` or `lib/lua/<ver>`, these are POSIX `/bin/sh` wrappers
   that export `SPA_PLUGIN_DIR`, `PIPEWIRE_MODULE_DIR`, `JACK_DRIVER_DIR`,
   `GCONV_PATH`, `LUA_PATH` and `LUA_CPATH` for the directories that exist,
   keeping any value already set in the environment, then `exec` the binary
   under `<prefix>/bin`. Otherwise `install/doinst.sh` creates relative
   symlinks from `/usr/bin` to `<prefix>/bin`.

Then the ELF architecture guard, the `/nix/store` gate (which also rejects
symlinks into `/nix/store`), the 11-line `install/slack-desc` check, and the
root-owned, name-sorted `tar -cJf` packaging run as in the default mode.

## Closure tarballs for monarchy-nix2txz.sh

`lib.mkClosureTarball` writes the runtime closure of any derivation as a
plain tar of `nix/store/<hash>-<name>` trees, the same archive as

```sh
tar -cf <name>-closure.tar -C / $(nix-store -qR "$OUT" | sed 's|^/||')
```

which is what `monarchy-nix2txz.sh --input` reads. Use it when the
conversion should happen on the Monarchy side.

```nix
# In a flake or nix expression with the target pkgs:
mkClosureTarball = import ./lib/mkClosureTarball.nix { inherit pkgs; };
mkClosureTarball { package = pkgs.hello; }   # compression = "gzip" | "xz" | "zstd" optional
```

From the command line, without editing the flake:

```sh
nix build --impure --expr '
  let
    flake = builtins.getFlake (toString ./.);
    pkgs = import flake.inputs.nixpkgs { system = "x86_64-linux"; };
    mk = flake.lib.mkClosureTarball { pkgs = pkgs.pkgsCross.riscv64; };
  in mk { package = pkgs.pkgsCross.riscv64.hello; }
'
ls result/    # hello-<version>-riscv64-closure.tar
```

Then on the Monarchy or Slackware build host:

```sh
scripts/monarchy-nix2txz.sh --input hello-<version>-riscv64-closure.tar \
  --name hello --version <version> --arch riscv64 --output-dir ./txz-riscv64
```
