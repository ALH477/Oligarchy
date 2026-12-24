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
