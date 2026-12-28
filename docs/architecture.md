# Oligarchy NixOS — Architecture

> Straight technical reference. The README is in-character satire; this file
> is the no-spin companion. The `flake.nix` and `CLAUDE.md` remain the source
> of truth for operational details; this document exists for navigability.

## 1. Overview

A single Nix flake that defines a complete NixOS distribution targeting the
**Framework 16 AMD 7040** (with Intel and NVIDIA Optimus fallbacks). The
build artifact is an operating system, not an application — there is
nothing to "run" beyond `nixos-rebuild switch`.

| | |
|---|---|
| Base | NixOS, nixpkgs `nixos-25.11` stable (`nixpkgs-unstable` available via the `unstable` overlay) |
| State version | `25.11` |
| Primary target | Framework 16 AMD 7040 (Ryzen 7 7840HS, Radeon 780M iGPU + optional Navi 33/RX 7700S dGPU expansion module) |
| Alternate targets | Framework 13 AMD 7040 (iGPU only, unverified on real hardware), pure Intel iGPU, Intel + NVIDIA Optimus dGPU |
| Primary desktop | Hyprland (Wayland); Plasma 6, X11 fallbacks |
| Kernel variants | `zen`, `xanmod`, `latest`, `lts` (6.12), `cachyos-bore` (opt-in) |
| DSP | Real-time coprocessor guest via KVM/QEMU on a routed tap, a NetJack2 hub for this host and ArchibaldOS companions; isolated cores `custom.vm.dsp.isolatedCores` |
| AI | Local Ollama on ROCm (AMD) / CUDA (Optimus) / CPU fallback; `ai-stack` CLI with presets |
| MCP | 10 dedicated, read-only Rust MCP servers — one per OS aspect, including the `ports-sec` auditor |
| Scale | ~70k lines of code across 285 files (35k Nix, 25k Rust) — see §1a |

### 1a. Scale

**70,097 lines of code across 285 tracked files** — 62,489 excluding blanks.

| language | files | lines | non-blank |
|---|---|---|---|
| Nix | 108 | 34,961 | 30,975 |
| Rust | 99 | 24,762 | 22,366 |
| Shell | 39 | 4,713 | 4,139 |
| Kotlin (the Android companion) | 26 | 3,570 | 3,241 |
| Python | 7 | 905 | 747 |
| C, Lua, WIT, Plymouth script | 6 | 1,186 | 1,021 |
| **total** | **285** | **70,097** | **62,489** |

Git-tracked source only. Not counted: generated lockfiles (`Cargo.lock` 12.3k,
`flake.lock` 2.7k), markup and config (`assets/demods_codex.html` 2.7k, plus
TOML/JSON/YAML/XML), Markdown, and anything the tree *packages* rather than
contains — the DCF-Talk Lua stack, for instance, is built by
`modules/demod-talk/` from an external input, which is why "pure-Lua chat
stack" and 155 lines of Lua are not a contradiction.

Two figures are worth more than the total.

**19% of the Nix and Rust is whole-line comments** — 10,025 of 53,341 non-blank
lines, and roughly even between the two languages (Nix 18%, Rust 20%). That is
not incidental. Most of the load-bearing decisions in this tree look arbitrary
or removable until you know what broke last time, so the reason lives next to
the code rather than only in a roadmap. Budget for it when reading: a 400-line
module here is often 300 lines of mechanism.

**14% of the Rust is inside `#[cfg(test)]`** — 3.6k of 25k, across 261 `#[test]`
functions in 20 crates — and that undercounts the testing, because the expensive
assertions are not in the crates at all. They are NixOS VM gates
(`nix build .#plugins-*`, `.#p2p-*`) which boot a real kernel to check what a
unit test structurally cannot: that a seccomp filter was honoured, that a
systemd sandbox is in effect, that a peer refuses what it should.

The ten largest subsystems by code:

| | lines |
|---|---|
| `home/` (Home Manager, themes, Hyprland, waybar) | 17,140 |
| `modules/oligarchy-p2p/` | 9,881 |
| `modules/oligarchy-plugins/` | 9,035 |
| `modules/hypr-controller/` | 4,119 |
| `modules/blipply-assistant/` | 3,406 |
| `modules/mcp-servers/` | 3,209 |
| `(root)` (`flake.nix`, `configuration.nix`) | 2,528 |
| `modules/oligarchy-forge/` | 2,221 |
| `modules/security/` | 2,111 |
| `modules/greeting/` | 1,503 |

`home/` being the largest is worth knowing before reading it: it is broad rather
than deep — a theme/palette system multiplied across many desktop apps — and
almost none of it is load-bearing for the security or DSP claims elsewhere in
this document. The two sub-flakes below it are the opposite: dense, heavily
gated, and where the interesting invariants live. Line count alone points a
reader at the wrong place to start.

## 2. Flake composition

<!-- truth:claim
id: six-hosts
kind: file_contains
path: flake.nix
pattern: nixosConfigurations.builder
-->
`flake.nix` defines six NixOS configurations — the primary laptop
(`nixosConfigurations.nixos`), the maintainer's own machine
(`nixos-asher`, a committed `extendModules` layer on top of `nixos`, see
below), three more laptops (`nixos-fw13`, `nixos-intel`, `nixos-optimus`)
and one headless CI build server (`builder`, §5d), plus the hardware-neutral `nixos-generic` target for any other x86_64 desktop or laptop — plus the installer ISO
(`packages.x86_64-linux.iso`).
<!-- truth:end -->

### Input layers (order matters)

`mkHost` assembles the system from three layers, in this order:

1. **Third-party modules** — `determinate` (Nix, from FlakeHub),
   `sops-nix` (secrets), `nixos-hardware` (`framework-16-7040-amd` profile),
   `demod-ip-blocker` (ingress blocklist), `lanzaboote` (secure boot,
   opt-in), `nixos-generators` (the ISO and the DSP guest image),
   `hydramesh` (`github:ALH477/HydraMesh`, deliberately not following
   nixpkgs), `nnnvim` (`github:ALH477/nnnvim`, the editor — also
   deliberately not following nixpkgs, see below), `yara-rules`
   (`flake = false`), `xpadneo-src` (`flake = false`, pinned to a tag —
   the Bluetooth Xbox pad driver built from source rather than taken from
   nixpkgs, because nixpkgs' package installs the kernel module without
   upstream's udev rules; see `modules/gamepad-bluetooth/README.md`).
   Note `fw-fanctrl` is **not** an input — that option comes from nixpkgs
   25.11 now and is configured in `modules/platform.nix`.
2. **Home Manager** — `home-manager.nixosModules.home-manager`, with
   `users.asher = import ./home/home.nix`.
3. **Local modules + sub-flakes** — pinned `path:` inputs for `boot-intro`,
   `greeting`, `blipply-assistant`, `vm-manager`, `demod-voice`, `dsp-ctl`,
   `mcp-servers`, `oligarchy-forge`, `oligarchy-plugins`, `demod-talk`,
   `minecraft`, `android-mirror`, `haven` — plus the `./modules/*.nix` files and `./configuration.nix`.

`specialArgs` threads `inputs`, `nixpkgs-unstable`, `vm-manager`,
`dsp-ctl`, `oligarchy-forge`, `mcp-servers`, `hydramesh`, `nnnvim`,
`demod-talk` and `haven` into every module. The commented-out
`archibaldos` input is the template for adding the external DSP
coprocessor when available.

### The editor input

<!-- truth:claim
id: nnnvim-module
kind: file_contains
path: flake.nix
pattern: nnnvim.nixosModules.default
-->
`custom.nnnvim` (enabled in `configuration.nix`) is Neovim 0.12 plus the
maintainer's config from `github:ALH477/nnnvim`, with every plugin and
language server pinned by that flake. `flake.nix` lists
`nnnvim.nixosModules.default` in `commonModules`, so it reaches every host
and the ISO.

Its input must **not** gain `inputs.nixpkgs.follows`. This is a harder
version of the `hydramesh` exception above: nnnvim needs neovim 0.12 for
`vim.pack`, `vim._core.ui2`, `:restart` and the runtime-bundled
`nvim.undotree`, and nixos-25.11 ships 0.11.7 and carries no
`vimPlugins.eldritch-nvim` attribute at all — so a `follows` fails at
*eval*, not at runtime, and the error names a missing plugin rather than a
Neovim version. The `unstable` overlay is no escape hatch either: the
`nixpkgs-unstable` pin is on 0.11.6. The module resolves its package from
nnnvim's own nixpkgs (the `hydramesh` pattern, §2 layer 1), so the cost is
one extra nixpkgs evaluation.

The ISO forces `custom.nnnvim.enable = false` (configuration.nix turns it
on for installed hosts, and the ISO imports `commonModules`) and
`custom.nnnvim.withLsp = false`. `vim` stays in
`environment.systemPackages` as the fallback for a config or plugin that
fails to evaluate.
<!-- truth:end -->

### `nixosConfigurations.nixos-asher`

<!-- truth:claim
id: asher-layer
kind: dir_exists
path: hosts/asher/
-->
A fourth layer on top of the three above, not a parallel host definition:
`nixos.extendModules { modules = [ ./hosts/asher ]; }`. `hosts/asher/`
carries `default.nix` (the toggles migrated off
`~/.config/oligarchy/local.nix` — feature flags plus one filesystem UUID,
nothing unsuitable for a public repo) and `state.nix` (the machine-mutable
persona/kernel state `oligarchy-ctl` used to write to
`~/.config/oligarchy/state.nix`, now relocated into the flake source tree
and imported by relative path so pure eval can read it). Because it's
`extendModules`, `nixosConfigurations.nixos` itself is untouched — a fresh
clone still gets exactly the fresh-clone-minimal config, and `nixos-asher`
is the one host that resolves with no `builtins.pathExists` guard involved
at all. `custom.localOverrides.expected = false` on this host (and on
`builder`) suppresses the pure-eval advisory described in §5, since neither
reads the out-of-repo files that advisory exists to catch.
<!-- truth:end -->

### Output shape

| Output | Purpose |
|---|---|
| `nixosConfigurations.nixos` | Framework 16 AMD (primary) |
| `nixosConfigurations.nixos-asher` | the maintainer's real Framework 16 — `nixos` + committed `hosts/asher/`, pure eval, no `--impure` |
| `nixosConfigurations.nixos-fw13` | Framework 13 AMD (iGPU only) |
| `nixosConfigurations.nixos-intel` | pure Intel iGPU |
| `nixosConfigurations.nixos-optimus` | Intel iGPU + NVIDIA dGPU (PRIME offload) |
| `nixosConfigurations.nixos-generic` | any other x86_64 desktop or non-Framework laptop; no board module, `framework = false`, `gpu = "auto"` unless `hosts/installed/platform.json` sets it |
| `nixosConfigurations.builder` | headless CI build server (`custom.ciBuilder.*`) — see §5d |
| `packages.x86_64-linux.iso` | hardware-neutral install ISO (Calamares-Plasma6 + a reduced module set); default installer target `nixos-generic` |
| `nixosModules.default` | the shared module stack (`commonModules` + Home Manager) for other flakes; alias `nixosModules.oligarchy`. No hardware file, no board module |
| `packages.x86_64-linux.default` | alias to `iso` |
| `packages.x86_64-linux.malwareScan` | build gate — YARA-scan the system closure |
| `packages.x86_64-linux.mcp-self-audit` | build gate — verify MCP workspace stays socket-free outside `ports-sec` |
| `packages.x86_64-linux.trvthnvke-docs` | build gate — every `truth:claim` in `AGENTS.md`, this file and `README.md` still matches the tree (policy: `.trvthnvke.toml`) |
| `packages.x86_64-linux.plugins-*` | five build gates for the plugin runtime — see §5b |
| `packages.x86_64-linux.p2p-*` | nine build gates for the P2P substituter — see §5c |
| `packages.x86_64-linux.test-*` | the five `tests/default.nix` VM suites — packages, NOT checks, so `nix flake check` stays KVM-free |
| `packages.x86_64-linux.forge-catalog` | build gate — every forge agent still renders a flake that parses |
| `packages.x86_64-linux.dsp-vm-qcow` | the DSP coprocessor guest image (`qcow-efi`) |
| `packages.x86_64-linux.oligarchy-hw-detect` | installer helper: picks the matching `nixosConfigurations.*` from DMI, probes CPU/GPU/battery/touchpad, and writes `hosts/installed/platform.json` with `--write-platform` |
| `checks.x86_64-linux.system` | the full system toplevel — `nix flake check` evaluates AND builds it. Needs no KVM, which is why the VM suites are `packages.test-*` instead |
| `devShells.default` | `nil` LSP, `nixpkgs-fmt`, qemu, virt-manager, debug tools |

## 3. `configuration.nix` — the toggle bank

The central system module. Most features are gated behind custom options
that **default to off** in their declaring module; enabling a feature
usually means setting its `custom.*` / `services.*` option to `true` here
rather than editing the module.

Option namespaces in play:

| Namespace | Handles |
|---|---|
| `custom.*` | `custom.steam`, `custom.gamepadBluetooth`, `custom.androidMirror`, `custom.audio`, `custom.dcfCommunityNode`, `custom.dcfIdentity`, `custom.mcpServers`, `custom.malwareShield`, `custom.nnnvim`, `custom.secrets`, `custom.secureBoot`, `custom.vpn`, `custom.windscribeApp`, `custom.kernel.variant`, `custom.platform.gpu`, `custom.platform.displayGpu`, `custom.security.hardening`, `custom.dsp.enable`, `custom.session`, `custom.locale` (language/timezone/keyboard/fonts — the single source `services.xserver.xkb`, Hyprland's `kb_*` and the `console.keyMap` ckbcomp derivation all derive from; `modules/locale.nix`), `custom.localOverrides.expected` (bool, default `true` — when true and evaluation is pure, emits a `warnings` entry saying the out-of-repo `~/.config/oligarchy/{local,state}.nix` overrides were not read; `hosts/asher` and `nixosConfigurations.builder` set it `false` since neither reads those files) |
| `services.*` | project-defined services like `services.ollamaAgentic`, `services.dcf-tray`, `services.boot-intro`, `services.oligarchyGreeting`, `services.dsp-vm` |
| `networking.firewall.strictEgress` | the nftables egress firewall (`modules/security/strict-egress.nix`). `allow.interfaces` is the full-tunnel-VPN escape hatch: it accepts by `oifname`, which hands the egress boundary to whatever is on the far end of that interface for as long as it is up |
| `hardware.cpuSecurity` | CPU/kernel mitigations (forced spectre/MDS/SRSO + MSR-write block) |

## 4. Installer ISO

Built separately via `nixos-generators` from a *reduced* module set layered
on the upstream Calamares-Plasma6 installer. The live image is hardware-neutral
(`isoModules` in `flake.nix`): no Framework board module, `custom.platform.framework = false`,
`gpu = "auto"`, `ahci` in the initrd and early microcode for AMD and Intel. The
installer's default target is `nixos-generic`. Every always-on production
service is force-disabled with `lib.mkForce` so the ISO stays lightweight
and installable:

```text truth:ignore
ollamaAgentic, dcfCommunityNode, dcfIdentity, dcf-tray,
strictEgress, cpuSecurity, hardening, malwareShield, secrets, mcpServers
```

**Convention:** when adding a new always-on service to
`configuration.nix`, check whether the ISO `mkForce` block in `flake.nix`
also needs a matching disable line.

## 4b. Installer helper + firmware updates

`nix run .#oligarchy-hw-detect` (also on the ISO's `$PATH` as
`oligarchy-hw-detect`) identifies Framework 13 vs 16 (or neither) via DMI,
prints the matching `nixosConfigurations.*` target (`nixos-generic` when it is not a Framework),
probes CPU vendor, GPUs (with PRIME bus IDs), system battery and touchpad, and with
`--write-platform <PATH>` writes those as `hosts/installed/platform.json`. Without that flag it prints a hardware summary and the next installation steps.
`oligarchy-new-host` creates `hosts/installed/` for an existing NixOS system, and
`oligarchy-doctor` checks it before a rebuild (see [onboarding.md](onboarding.md)). It also offers to check/apply
pending Framework BIOS/EC firmware via `fwupdmgr` (LVFS) before install —
`services.fwupd.enable = true` is already on in `configuration.nix`
(`UpdateOnBoot=false`; updates are manual, via the `fwupd-refresh` timer or
`fwupdmgr update`), forced on in the ISO too.

For the separate, much riskier question of changing the iGPU's UMA/framebuffer
RAM carve-out (a BIOS Setup NVRAM field, not anything Nix or the kernel
controls) see `docs/bios-uma-unlock.md` and the isolated
`devShells.bios-tools` — deliberately not part of any `nixosConfiguration` or
the ISO.

## 5. `modules/` — subsystems

Each `.nix` file declares the options + config for one subsystem. Several
directories are **self-contained sub-flakes with their own `flake.nix`**
and source trees, not plain modules — when changing one, build/iterate
inside that sub-flake; the top-level flake consumes it as a pinned `path:`
input.

### Plain modules

| Module | Responsibility |
|---|---|
| `modules/kernel.nix` | `custom.kernel.variant` — zen/xanmod/latest/lts/cachyos-bore. LTS is pinned to `linuxPackages_6_12` with EOL warnings evaluated against the nixpkgs input's `lastModified` (pure, dirty-tree-immune) |
| `modules/audio.nix` | PipeWire + WirePlumber + `custom.audio` |
| `modules/dcf-community-node.nix` | DeMoD Compute Fabric community node |
| `modules/dcf-identity.nix` | DCF identity / billing |
| `modules/dcf-tray.nix` | DCF tray controller (KDE/Qt) |
| `modules/agentic-local-ai.nix` | Ollama + ROCm/CUDA/CPU (`services.ollamaAgentic`) |
| `modules/secrets.nix` | sops-nix wiring for `custom.secrets` |
| `modules/windscribe-app/` | The vendor Windscribe client (`custom.windscribeApp`): Qt GUI, `windscribe-cli`, root helper daemon. A sub-flake, repackaged from the upstream GPLv2 release `.deb` because upstream's own build needs the network at configure time. The alternative to `modules/vpn.nix`, mutually exclusive with it by assertion. `modules/windscribe-app/README.md` |
| `modules/vpn.nix` | Windscribe over WireGuard (`custom.vpn`). Points `networking.wg-quick.interfaces.<n>.configFile` at a sops-held Windscribe config, then feeds the endpoint address into both `strictEgress.allow.ips` and `blocklists.allow.ips` so the outer encapsulated packet has a path out. Opt-in, defaults off, and on demand even when enabled — `autoStart = false`, driven by `oligarchy-vpn up`/`down`. No kill switch. `docs/vpn-windscribe.md` |
| `modules/secure-boot.nix` | lanzaboote signed boot chain + optional TPM2-sealed LUKS |
| `modules/platform.nix` | GPU/CPU/framework probes, `custom.platform.gpu`, kernel-module fixes (e.g. AMD `usb-storage.quirks=:u`), Framework "You are based" banner. On dual-AMD-GPU hosts, `custom.platform.displayGpu` (default `"dgpu"`) plus `dgpuPciId`/`igpuPciId` select which GPU client apps (games, anything launched from Hyprland) render on via Mesa `DRI_PRIME`. This never touches Hyprland/Aquamarine's own backend device — the compositor always uses the iGPU, since the dGPU module has no display engine path of its own and telling Aquamarine to open it as primary is a fatal, unrecoverable crash (see `docs/dgpu-steam-forcing.md`) |
| `modules/personas.nix` | `studio / gaming / dev / battery / minimal` — one-switch re-arming of kernel + DSP + AI + audio quantum + power (`minimal` is the fresh-clone default) |
| `modules/blipply-integration.nix` | Voice assistant wiring; reads the MCP over stdio |
| `modules/terminal/` | `custom.terminal` — the split between the **user** terminal (kitty, unchanged) and the **system** terminal, the one an admin action pops when it needs a visible window: the GUI path that runs `sudo nixos-rebuild switch`, the security sweeps, the repo update checks. A plain directory module: `default.nix` declares the options and builds the single wrapper `oligarchy-system-term` that every call site goes through, and `velocitty.nix` builds velocitty from the `velocitty` source input under the zig 0.16 in the `nixpkgs-zig` pin. `custom.terminal.xdg` additionally registers the user terminal with `xdg-terminal-exec`, which nothing in this tree did before. `patches/` carries two fixes that are byte-for-byte the commits proposed upstream; `upstream/` carries the drafts. Read-write, so it stays out of the MCP surface. Opt-in, off by default. `modules/terminal/README.md` |
| `modules/screensaver/` | `custom.screensaver` — an idle screensaver whose engine, `somnium`, is written in **Exsecutor** and comes from the `exsecutor` flake input. Nine effects, including a title card and the Exsecutor sigil turning under Exsecutor's own 3D engine. A plain directory module, not a sub-flake: `default.nix` declares the options and the on-demand user unit, `script.nix` builds `oligarchy-screensaver` (requests into `somnium`, raw 160x100 rgb24 frames into a fullscreen mpv), and `home/hyprland/default.nix` adds the hypridle listener. `backend` picks the C build or the freestanding fasmg one; both must render the same bytes. Opt-in, off by default — disabled it never fetches the input. `modules/screensaver/README.md` |
| `modules/gamepad-bluetooth/` | `custom.gamepadBluetooth` — finishes Bluetooth LE HID gamepad bonds (appearance `0x03c4` plus the HID UUID only; names are ignored, so an "Xbox" keyboard is never paired) and owns the xpadneo side of Bluetooth Xbox pads. Builds the driver from the `xpadneo-src` input and installs upstream's two udev rules, which nixpkgs' own package does not: without `70-xpadneo-disable-hidraw.rules` a pad bonds, binds, logs a flawless probe and delivers nothing to games, because SDL's HIDAPI backend claims it through the hidraw node Steam's `60-steam-input.rules` left readable. `hog-finish-bond --diagnose` is the read-only triage path. Defaults to `custom.steam.enable`. `modules/gamepad-bluetooth/README.md` |

### Sub-flakes

| Sub-flake | What it builds | NixOS module it exposes |
|---|---|---|
| `modules/greeting/` | Rust login-*shell* MOTD (Kitty graphics TUI), run via `programs.bash.loginShellInit` — not the greetd/login-prompt greeter (that's `tuigreet`, wired directly in `configuration.nix`). Disabled by default: `services.oligarchyGreeting.enable` is never set to `true`. | `nixosModules.greeting` |
| `modules/boot-intro/` | Rust boot-intro suite (FFmpeg-rendered CRT cinematic, 9 themes) | `boot-intro`/`default` (no `-tui`/`-api` variants exist) |
| `modules/blipply-assistant/` | Rust voice assistant (STT/TTS/VAD, UI, ollama integration) | its own `nixosModule` |
| `modules/demod-voice/` | local TTS / voice cloning (Coqui XTTS-v2, Piper) | `nixos-module.nix` |
| `modules/dsp-ctl/` | Rust TUI/CLI for the ArchibaldOS DSP VM | its own `nixosModule` |
| `modules/mcp-servers/` | 12-crate Rust workspace: 10 dedicated read-only aspect MCP servers + umbrella `oligarchy-mcp` + shared `core` | `nixosModules.default` |
| `modules/oligarchy-forge/` | sandboxed coding-agent runner — a TOML schema compiles to a generated flake building a `dockerTools.streamLayeredImage`, run via rootless Podman; Ratatui dashboard. **Read-write**, so deliberately outside the MCP surface | its own `nixosModule` (`custom.oligarchyForge`) |
| `modules/oligarchy-plugins/` | tiered sandboxed plugin runtime — one WIT ABI across three sandbox tiers, with per-instance W^X. The FX Bazaar's foundation. **Read-write**, so also outside the MCP surface. See §5b | `nixosModules.plugins` / `.default` |
| `modules/demod-talk/` | pure-Lua DCF chat stack (certified text + voice L3, SuperPack/Reed-Solomon transport, StreamDB history). Plaintext by design, so `interface` is mandatory and asserted to be WireGuard | `services.demod-talk` |
| `modules/android-mirror/` | USB scrcpy `phone-mirror` wrapper (H264, 0 video buffer, UHID, no DRI_PRIME) for playing phone games on the desktop. Off by default; `configuration.nix` mkDefaults it to `enablePersonalApps` | `nixosModules.default` (`custom.androidMirror`) |
| `modules/haven/` | self-hosted Discord alternative (Haven, **AGPL-3.0** upstream), built unmodified from an immutable release tag (never vendored). Sandboxed to a dynamic user with a near-total systemd hardening stanza (one deliberate exemption: `MemoryDenyWriteExecute=false` for Node's V8 JIT — see the module header). Tailnet-only: binds loopback, port admitted on `tailscale0` only; voice is peer-to-peer so no UDP/relay. `haven-smoke` boots it on loopback and probes `/api/version` | `nixosModules.default` (`services.oligarchyHaven`) |
| `modules/ArchibaldOS/` | the RT DSP guest OS, its own flake under `modules/ArchibaldOS/modules/` | its own modules |

### 5a. Boot → login ordering

```text truth:ignore
sysinit.target
  └─ framework-based-banner.service      (Framework hardware only; before= the next two)
multi-user.target
  └─ boot-intro-player.service           (mpv --vo=gpu on /dev/tty1, before= display-manager.service)
graphical.target
  └─ display-manager.service (= greetd)  (after/wants= boot-intro-player.service, restartIfChanged = false)
       └─ tuigreet → Hyprland session
```

`mpv --vo=gpu` holds DRM master while playing the boot-intro video; on exit
the primary plane can still show the last frame. The blank/unblank repaint
(`clear`/`printf`/`setterm --blank force|poke`) that fixes this lives in
`boot-intro-player`'s `EXIT` trap so it still runs if the unit is killed via
`TimeoutStartSec` or an external stop, not just on the natural-exit path.
`services.greetd.useTextGreeter = true` (since `tuigreet` is a TUI greeter)
makes nixpkgs's own `greetd.nix` module apply `TTYPath`/`TTYReset`/
`TTYVHangup`/`TTYVTDisallocate` to greetd's unit, so the VT greetd claims is
independently guaranteed clean regardless of what boot-intro left behind.
`restartIfChanged = false` on `greetd.service` is a separate, older fix:
without it, `nixos-rebuild switch` restarts greetd on nearly every rebuild
(its `ExecStart` embeds the store path + `$PATH`, which change every
generation), which kills the live Hyprland session it spawned.

### 5b. Plugin runtime (`modules/oligarchy-plugins/`)

`custom.plugins.*`. One WIT ABI (`oligarchy:plugin@0.1.0`) across three
sandbox tiers, selected per plugin from its `plugin.toml` manifest. The
point is **per-instance W^X**: `MemoryDenyWriteExecute` is decided per
plugin from a `jit = none|host|self` manifest field and written into a
systemd drop-in, rather than being set once for the whole machine. A plugin
that genuinely needs a JIT can have one without every other plugin
inheriting the concession.

| Tier | Isolation | `jit = "self"` gets W+X | Install path |
|---|---|---|---|
| `wasm` | wasmtime + WASI, in-process | no — the guest is a wasm sandbox | imperative or declared |
| `native` / `lua` | bwrap + Landlock + seccomp | no — the seccomp filter denies it | imperative or declared |
| `microvm` | a separate kernel (microvm.nix) | **yes**, inside the guest only | **declared only** |

Two structural rules hold the design up:

- **Nobody is in `nix.settings.trusted-users`.** Per the Nix manual that is
  root-equivalent. The trust anchor is instead a signed cache plus its
  pinned key, with every path verified before registration:
  `verify_signature` requires *both* a signature naming a key from
  `trustedPublicKeys` *and* `nix store verify` accepting it — because
  `nix store verify --sigs-needed 1` alone short-circuits for
  content-addressed paths, and `nix store add-path` needs no privilege.
  `custom.plugins.installers` is the option that exists so `trusted-users`
  does not have to be; it grants membership of the group owning the control
  socket, which is the only registry-mutating path.
- **The W^X rule lives in two mirrored places on purpose** —
  `Manifest::wx_enforced()` in `host/src/manifest.rs` and `wxEnforced` in
  `modules/plugins.nix`. Change one and you must change the other;
  `nix build .#plugins-wx-enforcement` boots a real kernel and asserts they
  agree.

Five build gates cover it, all needing KVM and therefore all deliberately
outside `nix flake check`:

| Gate | Proves |
|---|---|
| `plugins-wx-enforcement` | the tier/jit W^X split reaches the systemd unit |
| `plugins-policy-refusal` | policy refuses at *install* time, not at load time |
| `plugins-signed-install` | an unprivileged user can install a signed plugin and only a signed one |
| `plugins-tier1-runtime` | a real `.so` observes the W^X its manifest declared — probing six routes to executable memory, not one |
| `plugins-tier2-runtime` | a self-JIT plugin gets W+X inside a real microVM **and only inside it** (needs *nested* KVM) |

`docs/plugins-roadmap.md` is the integration record, including the known
gaps per stage and a falsification write-up (§4.1) of three W^X bypasses
that made an earlier version of the tier-1 claim false.

Like `oligarchy-forge` and `dsp-ctl` this is a **read-write** tool, so it
stays out of the MCP surface.

### 5c. P2P substituter (`modules/oligarchy-p2p/`)

`custom.p2pCache.*`. A loopback HTTP Nix binary-cache adapter, so Nix can
obtain NARs from peers **without Nix being patched and without its trust
model being weakened**. Nix believes it is talking to an ordinary
substituter at `http://127.0.0.1:5111`.

The rule the whole design reduces to:

> **P2P provides availability. Nix provides trust.**

The daemon sits on the untrusted side of that boundary and is built as if
hostile: unprivileged, no keys, no write access to the store, nobody in
`nix.settings.trusted-users`. Peers are sources of bytes and nothing else —
they supply no metadata, no signatures and no policy. Every path the adapter
serves is signature-checked and hash-checked by `nix-daemon` afterwards.

What makes it legal is that Nix's signature fingerprint
(`ValidPathInfo::fingerprint`) covers exactly `StorePath`, `NarHash`,
`NarSize` and `References`. `URL`, `Compression`, `FileHash` and `FileSize`
are unsigned, so the adapter rewrites those and nothing else —
`NarInfo::set` asserts against `SIGNED_FIELDS` rather than trusting its
caller.

Three measured facts the implementation depends on, reproduced against the
Nix installed here rather than inferred (`docs/p2p-substituter-roadmap.md`
§3.1):

- **`?trusted=1` on a substituter URI makes Nix accept unsigned paths** —
  silently, exit 0, no diagnostic. Guarded in three places because there is
  no runtime signal that it has happened.
- **Nix imposes no upper bound on what a substituter delivers.** `FileSize`
  is never checked and trailing bytes are discarded without complaint;
  64 MiB served against a 279 KiB claim succeeds. The adapter's byte cap is
  the only bound in existence.
- **Unknown `.narinfo` fields are ignored but do not survive re-emission**
  by Nix's own serialiser, so extended metadata is compatible without being
  durable.

The resolver chain, in order — the first two are verified in full *before*
a byte is sent, so a corrupt artifact yields a 404 rather than a partial
response:

```text truth:ignore
1. local cache      <stateDir>/nar/<narhash>.nar   verified in full, then served
2. local Nix store  nix-store --dump               verified in full, then served
3. upstream HTTP    decompress + verify + tee      streamed with one-chunk lookahead
```

The adapter serves the **canonical uncompressed NAR** (`Compression: none`,
`FileHash = NarHash`, `FileSize = NarSize`). That is a correctness
requirement, not a preference: Nix caches a narinfo for thirty days, so any
transport field derived from upstream's *compressed* bytes goes stale the
moment upstream re-compresses — which cache.nixos.org does. Every field the
adapter emits is now a function of signed, immutable data.

Peers sit between the local sources and upstream, and supply metadata as
well as bytes — a NAR cannot be verified without the signed `NarHash`, so a
transport that could not fetch a narinfo would be useless offline. A peer's
narinfo is upstream's, verbatim and signed; the adapter re-checks only that
it names the path that was asked for.

There are **two listeners**. The substituter surface is loopback-only and
proxies upstream; the peer surface (`custom.p2pCache.peer`, default off)
binds a real interface, never triggers an upstream fetch on a peer's behalf,
and serves nothing it has not verified. Peer addresses are restricted to
private ranges in code — the same set `strict-egress.nix` allows statically,
which is why a LAN swarm needs no firewall change.

`transport = "bittorrent"` swaps what sits at the peer step: the same peers,
but pieces pulled from all of them at once. Discovery is still the LAN peer
surface — no DHT, no trackers, no PEX — because every address dialled has to
come from the private-range peer list. Artifacts below
`swarm.minArtifactSize` (4 MiB, measured) never enter a swarm at all.

`servePackages` closes the inversion the first four stages left: a host could
only seed what it *fetched*, because a locally-built path has a narinfo nowhere
and a peer cannot verify a NAR without the signed `NarHash` in one. Listing
packages there builds them, GC-roots them, signs the ones that carry no
signature — precisely the locally-built ones — and publishes a minted narinfo
into a non-evictable `declared/` tier that the peer surface serves. Minting
needs a signing key and the Nix database, both of which the daemon is
deliberately denied, so it runs in a **separate root oneshot**
(`oligarchy-p2p-seed.service`); the key is not named in the daemon's config and
the daemon never opens it.

The consumer half, `trustedPublicKeys`, is the setting that extends trust. Nix
cannot restrict a key to a set of paths — but every narinfo a peer supplies
passes through this adapter, so `acceptFromPeers` bounds what a peer key may
speak for, and is mandatory whenever a key is trusted. Enforced in four places:
the transport loop (so one hostile peer cannot deny a path by answering first),
before persisting, on the durable read path, and on the peer surface so a lax
host does not relay onward. Every option defaults to `[ ]`, where the "peers are
sources of bytes and nothing else" rule holds exactly as written.

`oligarchy-p2p-selftest` exists because this subsystem's failures are
systematically invisible — three stages running, the bug was one a passing gate
could not distinguish from correct behaviour. It runs as a unit sharing the
daemon's sandbox, so `declared_refuses_a_write` tests the real confinement, and
its gate breaks each guarantee in turn to prove the checks can fail.

Staged: stage 6 is wired on `nixosConfigurations.nixos` only and **disabled
by default**, with `transport` defaulting to `"none"` and `servePackages` /
`trustedPublicKeys` to `[ ]`. Gates:
`nix build .#p2p-substituter-protocol`, `.#p2p-signature-refusal`,
`.#p2p-artifact-cache`, `.#p2p-two-node` (the repo's first multi-node VM
test), `.#p2p-swarm`, `.#p2p-no-peer-fallback`, `.#p2p-local-signing`,
`.#p2p-peer-scope` and `.#p2p-selftest`.

### 5d. CI build server (`modules/ci-builder.nix`)

`custom.ciBuilder.*`, off by default, wired on `nixosConfigurations.builder`
only. It exists because everything above this line was opt-in: sixteen
`nix build .#<gate>` outputs and five `runNixOSTest` suites, none of which
any flake output or CI system referenced. They guarded against the author
forgetting, which is the one moment they could not fire.

**Four lanes, split by trust rather than by cost.** `ALH477/Oligarchy` is a
public repository, and a fork's pull request carries its own copy of
`.github/workflows` — so any self-hosted job a fork can trigger is arbitrary
code execution on the maintainer's LAN.

| lane | file | trigger | runner |
|---|---|---|---|
| eval | `eval.yml` | push + PR, **including forks** | GitHub-hosted |
| gates | `gates.yml` | push to `main`, dispatch | self-hosted, on the host |
| nightly sweep | `gates.yml` | schedule | self-hosted, on the host |
| agents | `agents.yml` | PR (same-repo only), dispatch | self-hosted, in a microVM |

The controls are layered because none is sufficient alone. `gates.yml` has
**no `pull_request` trigger at all** — a runner cannot be reached by a job
that never starts. The runners register with `ephemeral = true`, so one job
cannot leave state for the next. And every self-hosted job in `agents.yml`
requires `head.repo.full_name == github.repository`, including the *catalog*
job that reads no diff and holds no key — it still runs `nix build` over
checked-out source, and a Nix build executes that source's own build scripts.

**Why only the agent lane runs in a VM.** Putting every runner in a guest
looks stricter and breaks `plugins-tier2-runtime`, which already boots a
microVM inside a NixOS test VM: a runner in a guest puts its inner guest at
L3, and that gate asserts `/dev/kvm` against a fifteen-second boot budget
that stops measuring anything under emulation. The gate lane only ever runs
code already pushed here, so the trigger restriction is the right control
there. The agent lane is the one that reads untrusted diffs *and* holds
model API keys, so it gets the disposable guest.

Two hardware facts the module encodes. **Nested KVM** is required by
`plugins-tier2-runtime` and by nothing else; `custom.ciBuilder` asserts on it
rather than letting the gate silently degrade, and picks `kvm_amd` vs
`kvm_intel` from `custom.platform.cpu` instead of hardcoding a vendor.
**Disk** is sized by `malwareScan`, which realizes the entire system closure
— 4096 paths / 48.6 GiB by the §3.1 measurement in the P2P roadmap — which is
why `nix.gc` is on by default here and off everywhere else.

Every lane is additionally **disabled by default** at the workflow level:
nothing runs until the repository variable `OLIGARCHY_CI` is `true`, and the
agent lane needs `OLIGARCHY_CI_AGENTS` on top of that, because it is the only
lane that costs money per run.

## 6. `vm-manager/` — VMs

A sub-flake providing two NixOS modules — `quickemu-vm` and `dsp-vm` —
plus per-VM definitions in `vm-manager/config/`:

- **DSP VM** — latency-critical RT guest (NetJack2 over a routed tap,
  `dsp0`, guest `10.78.0.2`; CPU isolation via
  `custom.vm.dsp.isolatedCores`, default `[ 0 1 ]`). The headline feature.
  The runner is `vm-manager/modules/dsp-vm.nix` (`custom.vm.dsp`, unit
  `archibaldos-dsp`); the guest OS itself is `modules/dsp-guest.nix` plus
  ArchibaldOS's NetJack2/engine/control-bridge modules, built from the
  host's values with `nix build .#dsp-vm-qcow` (`qcow-efi` format — the
  firmware is OVMF, and a plain `qcow` image has no ESP). `vm-manager/config/archibaldos-dsp.nix` and
  `modules/archibaldos-dsp-vm.nix` are older, smaller definitions that
  predate this and are imported by nothing; do not edit either expecting
  it to affect the running guest. See §10.
- **Coding sandbox** — development isolation
- **Kali** — penetration-testing guest
- **OpenWRT** — router simulation

Tier 2 of the plugin runtime (§5b) brings microvm.nix's host module onto
the same machine. There is no option collision — microvm.nix writes
`users.users.microvm`, `systemd.targets.microvms`, `/var/lib/microvms` and
`boot.kernelModules += [ "tap" "vhost_net" ]` (plus `vhost_vsock`, which
the plugin module adds), while vm-manager writes `custom.vm.*` and its own
services — but both want `/dev/kvm`, and that interaction is unexercised.
`microvm.autostart` is deliberately left empty: a plugin's guest is started
by its own unit's `Requires=`, so autostarting would give one guest two
owners.

## 7. `home/` — Home Manager

User environment for `asher`. `home/home.nix` is the entrypoint; it
builds a feature/profile set (`defaultFeatures`, `profiles/`) that gates
desktop pieces, and a theme/palette system in `home/themes/` (the
`p` / `activeTheme` shorthand seen throughout).

8 palettes live in `home/themes/default.nix` as the single source of
truth; `home/apps/theme-variants.nix` renders every palette (not just the
active one) to `~/.config/oligarchy/themes/<id>/` — a JSON palette dump
plus each themed app's own pre-rendered config variant (waybar CSS, wofi
CSS, hyprlock conf, GTK3/4 CSS, a Kvantum theme directory per palette,
a kitty colors-only conf). `theme-switch.sh` reads only these Nix-rendered
files (`toggle`/`set <id>`/`gui`/`cli`/`current`/`list`) and actually
re-skins every consumer live — no rebuild needed — by re-pointing each
app's Home-Manager-managed symlink at the selected variant, rewriting
Kvantum's active-theme pointer, and pushing new colors into running kitty
windows via `kitty @ set-colors` (kitty.nix sets `allow_remote_control` +
a `{kitty_pid}`-suffixed `listen_on`, since the three pre-spawned
scratchpad kitty processes would otherwise collide on one static socket
path). The next `home-manager switch` still resets everything to whatever
`activeThemeName` declares — this is a live preview/override, not a second
source of truth.

Layout split:

```text truth:ignore
home/
├── apps/      — KDE/Qt/GTK theming
├── hyprland/  — Hyprland config
├── waybar/    — Waybar widgets (DCF/Ollama/DSP/caffeine/repo-update indicators)
├── x11/       — X11 fallbacks
├── terminal/ — Kitty/foot/shell integrations
├── shell/     — zsh/fish aliases, completions, prompts
└── themes/    — the palette system
```

Many `home/apps/*` modules take a `theme`/palette argument rather than
reading global config, so the same module builds differently against
different palettes.

### 7a. Control center (`home/apps/control-center/`)

Plain bash, deployed to `~/.local/bin`, sharing one action registry so the
two front-ends and the phone-bridge passthrough (`modules/hypr-controller/`)
never duplicate dispatch logic:

- `oligarchy-ctl` — the registry itself: `status` / `cats` / `items <cat>`
  / `all-items` (every category's actions flattened into one list, for
  fuzzy search) / `run <action-id>`. ~50 actions across 10 categories
  (appearance, ai, dsp, dcf, network, security, power, persona, rig,
  system). Mutates live state (`hyprctl keyword`, `pw-metadata`,
  `powerprofilesctl`) and persists build-time choices (persona/kernel/gpu)
  to `~/.config/oligarchy/state.nix` (outside the repo, requires `nixos-rebuild switch --impure` to be picked up) — this is the read-write control layer,
  deliberately separate from the read-only MCP surface. `OLIGARCHY_STATE_NIX`
  overrides the write target and `OLIGARCHY_REBUILD_FLAGS` overrides the
  rebuild command's flags (default `--impure`); on the maintainer's own
  machine (`hosts/asher/default.nix`) the former points at the committed
  `hosts/asher/state.nix` and the latter is empty, which together are why
  `nixos-asher` rebuilds pure — see §2.
- `oligarchy-menu` (wofi, Super+D) / `oligarchy-control` (fzf, terminal) —
  both support the category→action browse and a flat "🔎 Search all
  actions…" entry point.
- `persona-menu` (`oligarchy-ctl run persona-menu`) — one-shot picker
  showing all 4 personas with the active one checked, switching via the
  same `apply_persona` logic the flat items use.
- `dcf-control` — small fzf panel over the `dcf` category's read-only
  status (`hydramesh-status`/`-logs`) and mutating actions
  (`hydramesh-restart`/`-pull`); bound directly to `$mod SHIFT, D` when
  `features.enableDCF`.
- `ai` category's `forge-agent` entry launches `oligarchy-forge run --
  $OLIGARCHY_FORGE_AGENT` (default `claude`, a `home.sessionVariables`
  override) when `oligarchy-forge` is installed — see §10 for the agent
  catalog that command can select from.
- `system` category's `repo-check` / `repo-pull` wrap
  `home/scripts/repo-update-check.sh` and a fast-forward-only `git pull`.
  That same script backs waybar's `custom/repo-updates` badge
  (`features.enableDev`-gated): a systemd user timer fetches every 30
  minutes and notifies once per new remote SHA (never repeats for a commit
  already surfaced); the badge itself only polls cached refs (no network
  call) and renders nothing at all when clean — confirmed by screenshotting
  a live instance with deliberately obnoxious CSS on the module, not just
  assumed from an empty string. Resolves whichever branch is actually
  checked out and its real upstream (`@{u}`, falling back to
  `origin/main`/`origin/master`) rather than assuming a branch named
  `main` — the real deployed checkout at `/etc/nixos` is on `master` with
  no upstream configured at all, which a hardcoded comparison would have
  silently done nothing for.

## 8. Security — the iron curtain

Layered defence, with every control a declarative NixOS option that
defaults to off unless noted. See `docs/security-hardening.md` for the
rollout runbook.

| Control | Module / option | Default | Notes |
|---|---|---|---|
| CPU/kernel mitigations | `hardware.cpuSecurity` (preset `hardened`) | **on** | Forced spectre/MDS/SRSO mitigations, MSR-write block, kernel-image protection |
| SSH keys-only + fail2ban | `custom.security.hardening` (preset `hardened`) | **on** | `PasswordAuthentication no`, `AllowUsers`, `MaxAuthTries 3`; brute-force banning with private ranges exempt. Lockout-guard assertion requires a declared key |
| AppArmor + auditd | `custom.security.hardening.{apparmor,auditd}` | off (soak first) | Flip on after a clean soak; complain-first profiles |
| USBGuard | `custom.security.hardening.usbguard` (preset `paranoid`) | off | Blocks newly-plugged USB; disruptive with Framework expansion cards |
| Strict egress firewall | `networking.firewall.strictEgress` | **on, dry-run** | Default-deny outbound allowlist as a standalone nft `output` table (coexists with the ingress firewall + IP blocker). In dry-run on the deployed host since 2026-08-16 after a resolver bug (empty dynamic sets) made the previous "enforcement" hollow. The resolver now uses `${pkgs.getent}/bin/getent`, and the status script reads set counts from `/run/strict-egress/status` (written by the resolver) instead of calling `sudo nft` (which silently failed without passwordless sudo). `recovery.failOpen = true` still flushes the chain if `cache.nixos.org` becomes unreachable after enforcement, so a bad allowlist can't brick a rebuild |
| Malware Shield | `custom.malwareShield` (level `monitor`) | **on** | ClamAV + lynis/unhide + AIDE + YARA; log-only until you raise to `quarantine`. YARA walks via `find(1)` (no `-L`) to dodge symlink cycles. `custom.malwareShield.yara.excludePaths` skips known structural false positives: Claude Code transcripts, opencode transcripts/logs (`~/.local/share/opencode/{storage,log}` — same structural issue as Claude: AI-agent conversation logs legitimately contain EICAR strings and shell one-liners as text), and this repo's own `modules/security/yara-rules/eicar.yar` + `docs/security-hardening.md` (both legitimately contain the EICAR test string — the rule *is* the EICAR test, and self-matches whenever a checkout of this repo lives under a scanned path). Closure scanned at build via `nix build .#malwareScan` |
| Ingress IP blocklist | `services.demod-ip-blocker` | **on** | Refreshes every 24h |
| Rootless Docker | `virtualisation.docker.rootless` | **on** | Daemon runs as the user; no root-equivalent `docker` group |
| Secure Boot | `custom.secureBoot.enable` | off | lanzaboote signed chain + optional TPM2 LUKS |
| Secrets | `custom.secrets` (sops-nix) | **on** | Age key lives at `/var/lib/sops-nix/key.txt` (never in-store); encrypted `*.enc.env` only |
| Plugin runtime W^X | `custom.plugins` (`allowedTiers`, `allowSelfJit`, `requireSignature`) | **on** on `nixos` (`allowSelfJit = false`) | Per-*instance* `MemoryDenyWriteExecute` from the plugin's own manifest, plus a seccomp filter that also denies anonymous `PROT_EXEC`, `ptrace` and `userfaultfd`, and `NoExecPaths=/ <stateDir>` against plain-file dual mapping. `allowSelfJit = false` on the workstation: `jit = "self"` plugins are only permitted inside a tier-2 microVM, where W+X lives inside the guest kernel. Signed-only install with nobody in `trusted-users`. See §5b |
| MCP runner path pinning | `runner::run` in `modules/mcp-servers/crates/core/src/runner.rs` | **on** | Allowlisted CLIs resolve ONLY against `/run/current-system/sw/bin` (pinned). Resolved paths are canonicalized and verified to live under `/nix/store` or `/run/current-system`. The ambient `PATH` is never consulted — closing the PATH-shadowing attack where a file written to `~/.local/bin` (or any earlier PATH dir) gets executed under the aspect's identity. Programs not in the pinned path return `Error::NotInPinnedPath` |
| Thunderbolt auto-authorize | udev rule in `configuration.nix` | **removed** | Thunderbolt devices are no longer auto-authorized on hot-plug. `hardware.bolt.enable` provides the userspace authorization path (`boltctl authorize <uuid>` or desktop prompt). Closes the evil-maid/DMA prerequisite on a travel laptop |
| Disk encryption | LUKS / Secure Boot / vault preset | **off** (planned: Phase R of the security overhaul) | No LUKS on root; Secure Boot off; `cpuSecurity.preset = "hardened"` (not `vault`). The reinstall-with-LUKS + Secure Boot + vault-preset path is planned — see `docs/security-hardening.md` Phase R |
| Steam/game sandbox | `steam-noswap.slice` + `systemd-run` launch wrapper (icewm menu + `home/apps/desktop-entries.nix`) | **on** | `MemorySwapMax=0` (isolates games from swap/zram — a memory ceiling OOM-kills the game instead of thrashing) plus `NoNewPrivileges`, `ProtectHostname`/`Clock`/`Kernel{Tunables,Logs,Modules}`/`ControlGroups`, `RestrictSUIDSGID`, `LockPersonality`. No `ProtectHome` — Steam's library is in `$HOME`. Deliberately excludes `RestrictNamespaces`/`SystemCallFilter` (breaks Proton's pressure-vessel sandbox), `MemoryDenyWriteExecute` (breaks Wine/Mono JIT), `RestrictRealtime` (GameMode may want RT scheduling) |

`oligarchy-security status` (also `oligarchy-ctl status`, the DCF tray,
and the MCP `security_status` tool) reports live posture.

### `strict-egress` mechanics (`modules/security/strict-egress.nix`)

A standalone nft `output` table that **default-denies outbound traffic**
except for an allowlist of:

- **static IPs** — private nets + `cfg.allow.ips`
- **domains** — `cfg.allow.domains` + preset bundles (e.g. `nix`, `gaming`,
  `dev`) + `autoDetectDomains` (resolved from known-daemon configs)
- **ports** — `cfg.allow.ports`
- **uids** — `cfg.allow.uids` (allow specific daemons to egress
  regardless of destination)

`recovery.dryRun = true` switches the policy to `accept` and logs
`WOULDBLOCK` lines for every would-have-been-denied flow, letting you
soak-shape the allowlist before flipping to enforcement. The `nixos` host
has completed that soak and now runs with `recovery.dryRun = false`
(enforcing). A curl probe (`recovery.failOpen`) guards activation to avoid
locking the host out if the allowlist turns out to be wrong.

The table coexists with the upstream NixOS ingress firewall — it adds a
new `output` hook rather than replacing the firewall chain.

## 9. MCP servers — the agent surface

Ten dedicated, **read-only** Model Context Protocol servers — one per
OS aspect, including the `ports-sec` auditor. All are
Rust binaries spawned by Claude Code / Blipply over stdio, with no network
listener and no remote-plugin fetch. The agent surface can never mutate
the running system.

See `docs/mcp-servers-roadmap.md` for the full design + living roadmap;
the short form:

| Aspect | Binary | Surface (read-only) |
|---|---|---|
| system | `oligarchy-system-mcp` | `system_status`, `service_status`, `journal_tail`, `kernel_options`, `gpu_options`, `dry_build`, `flake_check`, `list_modules`, `read_module` |
| net | `oligarchy-net-mcp` | `egress_status`, `egress_test_host`, `dns_resolve`, `nft_list_sets`, `ip_blocker_status` |
| dcf | `oligarchy-dcf-mcp` | `dcf_status` (community-node container), `mesh_peers`, `identity_status` (sops config presence only — no decrypt), `tray_status` |
| hydramesh | `oligarchy-hydramesh-mcp` | `hydramesh_status`, `hydramesh_peers`, `hydramesh_metrics`, `hydramesh_version`, `dcf_node_status`, `dcf_node_peers`, `node_service_status`, `node_config`, `hydramodem_status`, `hydramodem_loopback` |
| dsp | `oligarchy-dsp-mcp` | `dsp_status`, `audio_pipeline_status`, `dsp_vm_status`, `netjack_latency` |
| ai | `oligarchy-ai-mcp` | `ai_status`, `ollama_models`, `ollama_running`, `blipply_status`, `voice_status` |
| vm | `oligarchy-vm-mcp` | `vm_list`, `vm_status`, `vm_disk_usage`, `vm_port_forwards` |
| secrets | `oligarchy-secrets-mcp` | `secrets_inventory` (redacted metadata), `sops_status`, `age_keys_present` — **no decrypt path by construction** |
| storage | `oligarchy-storage-mcp` | `disk_usage`, `directory_sizes`, `largest_files`, `nix_gc_roots`, `nix_closure_size`, `nix_generations`, `gc_pressure` — no binary on its allowlist can delete |
| ports-sec | `oligarchy-ports-sec-mcp` | `listening_ports`, `egress_coverage`, `local_api_scan`, `nmap_self_scan`, `mcp_self_audit`, `tls_cert_check` |

<!-- truth:claim
id: runner-allowlist
kind: file_exists
path: modules/mcp-servers/crates/core/src/allowlist.rs
-->
Each aspect server reaches a CLI only through `runner::run(ASPECT, prog, …)`,
which refuses and audit-logs any `prog` outside that aspect's list in
`modules/mcp-servers/crates/core/src/allowlist.rs`. That check is at
**runtime**. The runner then resolves `prog` against a **pinned** directory
(`/run/current-system/sw/bin` only) and canonicalizes the result, refusing
anything whose target is not under `/nix/store` or `/run/current-system` —
so the ambient `PATH` (which includes `~/.local/bin`, `~/.cargo/bin`, etc.)
is never consulted, closing the PATH-shadowing attack. The build-time gates
(`crates/core/tests/no_open_sockets.rs` and `nix build .#mcp-self-audit`)
source-scan every crate for socket and HTTP-client patterns; they do *not*
verify `Command::new` literals against the lists, so a crate bypassing
`runner::run` would slip past them.
<!-- truth:end -->

### `ports-sec` — the dedicated auditor

Six read-only tools that together answer "are all API and ports
secured?":

1. `listening_ports` — parses `/proc/net/{tcp,tcp6,udp,udp6}` directly
   (no `ss` spawn) and flags binds on `0.0.0.0` / `::` as
   `exposed_to_lan`. PID/unit resolution is a future polish.
2. `egress_coverage` — diffs the well-known endpoints table
   (`crates/ports-sec/src/known_endpoints.rs`) against the live
   `nft list table inet strict-egress` ruleset + the resolver log;
   proposes exact `nft add element …` lines for gaps but never applies
   them.
3. `local_api_scan` — opens a `reqwest::Client` **bound to `127.0.0.1`
   only** and probes each known local API for status + auth. The ONE
   crate allowed to open sockets, gated behind a feature flag
   `allow-loopback-socket`; the rest of the workspace is source-scanned
   to confirm it doesn't.
4. `nmap_self_scan` — runs `nmap -sT -p- 127.0.0.1` and `::1`
   (loopback-only, hard-coded); optional LAN scan validates the iface
   via `ip -o link` before doing anything.
5. `mcp_self_audit` — meta-security for the MCP project itself: walks
   every crate's `src/**/*.rs` for forbidden patterns
   (`TcpListener::bind`, `reqwest` outside `ports-sec`, etc.) and
   verifies `.mcp.json` has no URL/HTTP transport entries. Doubles as
   the `nix build .#mcp-self-audit` build gate.
6. `tls_cert_check` — parses certbot PEM-on-disk certs under
   `/var/lib/acme/*/fullchain.pem` with `x509-parser` and reports
   subject / issuer / `not_after`.

### Umbrella router

`oligarchy-mcp` is a thin exec-spawn multiplexer. `.mcp.json` invokes it
with one aspect argument and the umbrella `execvp`'s into the matching
`oligarchy-<aspect>-mcp` binary. It imports **no** allowlist — a
compromised umbrella cannot grant new capabilities. The legacy Blipply
`command = "oligarchy-mcp"` (no args) execs into `system` by default,
keeping the old spawn working unchanged.

### 9a. Process topology (not a microservice mesh)

Oligarchy is one NixOS host. Isolation is systemd + stdio + Unix sockets,
not a service mesh. Do not add HTTP between these processes.

    agent (Claude/Blipply)
      └─ stdio  oligarchy-mcp <aspect>     # umbrella, zero capabilities
                  └─ execvp oligarchy-<aspect>-mcp
                        └─ runner::run(ASPECT, cli, argv) only

    read-write, never in .mcp.json:
      oligarchy-plugind  -- Unix socket /run/oligarchy/plugind
      oligarchy-plugin@  -- instances, not the supervisor
      oligarchy-p2pd     -- loopback HTTP 127.0.0.1:5111 (Nix substituter)
      dcf-mesh-agent     -- UDP 7801 (off)
      minecraft-dcf-sidecar -- console FIFO + Bedrock ws 19134 on the tunnel (off)
      dcf-hypr-agent     -- UDP 7100 → hypr sockets + oligarchy-ctl (off)
      docker-dcf-sdk     -- 0.0.0.0:7777/50051/8888 (off, image unpinned)
      docker-dcf-id      -- :4000 (off, image unpinned)
      archibaldos-dsp    -- QEMU, guest 10.78.0.2 on tap dsp0 (enable is local.nix):
                            NetJack2 UDP 19000, dsp-ctl TCP 7777 (host only),
                            DCF UDP 47000; companions reach it via wg-companions
      dsp-vm-route       -- nft forward table scoping dsp0 <-> forwardFrom
      dsp-netjack (user) -- PipeWire netjack2 driver -> the guest (on demand)

HydraMesh is packages (`dcf`, `hydramesh` CLIs), not a daemon.

Adding an MCP aspect means editing every list named in
`modules/mcp-servers/README.md` (allowlist, umbrella, flake aspectNames,
nixos-module aspectNames, `.mcp.json`, README, this table). Miss one and
the umbrella prints `exec failed` with no compile error.

`docker` is on the dcf and hydramesh MCP allowlists, but both tools pass
only `docker inspect --format '{{.State.Status}}' dcf-sdk`. The binary
allowlist is wider than the argv; do not add more docker verbs.

## 10. DSP coprocessor — the headline feature

A real-time audio DSP guest running on the same hardware as the chaotic
Linux host, isolated so that the host can thrash (Doom at 300+ FPS) while
the guest keeps audio latency low. The guest is defined in
`modules/dsp-guest.nix` and built via `nix build .#dsp-vm-qcow`; the host
runner is `vm-manager/modules/dsp-vm.nix` (`custom.vm.dsp`).

| | |
|---|---|
| Host kernel | CachyOS/Zen/XanMod/latest/lts/BORE (per `custom.kernel.variant`) |
| RT guest | ArchibaldOS on `linuxPackages_xanmod_latest` via KVM/QEMU. `linuxPackages-rt`/`-rt_latest` and CachyOS RT were removed from nixpkgs; XanMod carries the RT patch set instead — anything older in this repo saying "PREEMPT_RT kernel" means this now |
| Isolation | `custom.vm.dsp.isolatedCores`, default `[ 0 1 ]` — not just core 0 |
| Audio bridge | NetJack2 over a routed tap, not shared memory: the guest runs the manager (UDP 19000) and the DeMoD engine; this host joins with PipeWire's netjack2 driver (`dsp-netjack`), companions with jack2's netadapter through `wg-companions`. The old `jack_netsource` units on port 4713 could not form a link and are gone. Gates: `.#dsp-netjack-tests`, `.#dsp-route-contract` |
| Latency | 0.38–0.66 ms @ 96 kHz / 32–64 samples and ~1.33 ms measured are old, theoretical/pre-XanMod numbers, carried here for history only — the current XanMod guest has not been re-measured |
| Recovery | no kexec path is defined anywhere in `modules/dsp-guest.nix`; restart is `systemctl restart archibaldos-dsp` on the host |
| Arming | `studio` persona documents *intent* only — `p.dsp` does not touch `custom.vm.dsp.enable` (`modules/personas.nix`). Real path: set `custom.vm.dsp.enable = true` in `~/.config/oligarchy/local.nix` (`nixos-rebuild switch --impure`), then arm at runtime with `dsp-arm` or `systemctl start archibaldos-dsp`. `autoStart` defaults to `false` because starting the VM binds the second xHCI controller to `vfio-pci`, pulling it out from under the host |

Personas (`studio / gaming / dev / battery / minimal`) retune kernel, AI
tier, audio quantum, gamemode and power in one switch. They do **not**
flip `custom.vm.dsp.enable` — that stays in local.nix (see the Arming
row above). Runtime toggles (power profile, animations, live PipeWire
quantum) flip instantly; build-time pieces are written to
`~/.config/oligarchy/state.nix` and applied on the next `nixos-rebuild switch --impure` — except on the maintainer's own machine, where they land in the committed `hosts/asher/state.nix` and `nixos-asher` picks them up with no flags (§7a).

**DSP Rigs — Pedalboard as Code** (optional via `custom.dsp.enable`):
declarative LV2 plugin chains *and* Faust `.dsp` programs that run as JACK
clients and hot-swap like personas. Your tone is a line in your NixOS
config.

## 11. Local AI

`services.ollamaAgentic` + the `ai-stack` CLI manage a local Ollama
deployment on whichever silicon the host has — ROCm (AMD), CUDA
(Optimus), or CPU fallback.

| Preset | VRAM | Parallelism | Use case |
|---|---|---|---|
| `cpu-fallback` | — | 1 | no GPU |
| `default` | 8 GB | 4 | basic GPU |
| `high-vram` | 16 GB | 8 | RTX 3090/4090 |
| `rocm-multi` | 24 GB | 12 | AMD multi-GPU |
| `pewdiepie` | 24 GB+ | 16 | absolute maximum |

DeMoD Voice (Coqui XTTS-v2 + Piper) provides local TTS / voice cloning.

## 12. DCF — DeMoD Compute Fabric

Real-time agent-to-agent fabric split across three modules:

- `dcf-community-node` — the mesh node
- `dcf-identity` — identity / billing with sops-protected keys
- `dcf-tray` — KDE/Qt tray controller for the user session

All run in hardened rootless Docker containers with least-privilege
secrets management. The tray auto-starts on login.

DCF containers (`modules/dcf-community-node.nix`, `modules/dcf-identity.nix`)
pull `alh477/dcf-rs:latest` and `alh477/dcf-id:latest`. That is not a Nix
pin. Do not enable either option until the image is replaced with a digest
(`image = "alh477/dcf-rs@sha256:…"`). Firewall opens 7777/50051/8888/4000
on `0.0.0.0` when they are on. Host-visible bind ports in
`modules/hydramesh.nix` (`/etc/hydramesh/dcf_config.toml`) must stay
identical to the container TOML in `dcf-community-node.nix`; the hydramesh
MCP `node_config` tool reads the host copy.

## 13. Conventions

<!-- truth:claim
id: pkgs-config
kind: file_contains
path: flake.nix
pattern: allowUnfree = true
-->
**Unfree allowed, broken not.** `pkgsConfig` in `flake.nix` sets
`allowUnfree = true`, so builds may pull proprietary firmware/drivers
(NVIDIA, etc.). `allowBroken` was removed on purpose (AGENTS.md rule 11):
a known-broken package is overridden individually, never waved through
tree-wide.
<!-- truth:end -->

- **Pin everything through the flake.** New external dependencies become
  flake inputs, not ad-hoc fetches — the project explicitly avoids
  unpinned sources.
- ** Secrets** use `sops-nix`. `secrets/` is git-ignored except
  `secrets/.sops.yaml`. Never commit decrypted material, `*.age`, or
  `secrets/secrets.yaml`.
- **State version is `25.11`** on `nixos-25.11` (nixpkgs stable). Keep new
  modules consistent with that. `nixpkgs-unstable` is available via the
  `unstable` overlay for cherry-picks — but only where the pin is new
  enough. When it is not, the answer is a separate flake carrying its own
  nixpkgs and consumed as a package, never a `follows` (see §2, the editor
  input).
- **MCP servers are read-only + dry-run by construction.** The agent
  surface can never mutate the running system. Each aspect server has a
  compile-time-checked CLI allowlist; the `ports-sec` crate is the only
  one permitted to open sockets (loopback-only, feature-gated). `nix
  build .#mcp-self-audit` enforces this at the project level.

## 14. Related documents

| Doc | What it covers |
|---|---|
| `CLAUDE.md` | operational guidance for Claude Code working on this repo |
| `docs/architecture.md` | this file — the straight technical reference |
| `docs/mcp-servers-roadmap.md` | the MCP server design + living roadmap |
| `docs/plugins-roadmap.md` | the plugin runtime design + integration record (§5b) |
| `docs/p2p-substituter-roadmap.md` | The P2P substituter: the binary-cache protocol facts it rests on, the trust boundary, the staging record and the known gaps per stage. |
| `docs/oligarchy-forge-roadmap.md` | the sandboxed coding-agent runner's design + roadmap |
| `docs/dgpu-steam-forcing.md` | why the compositor never renders on the dGPU |
| `docs/bios-uma-unlock.md` | the iGPU UMA carve-out procedure (out-of-band, not Nix) |
| `docs/security-hardening.md` | security rollout runbook (presets, soak steps) |
| `docs/secure-boot-enrollment.md` | secure-boot enrollment procedure |
| `docs/dcf-mesh-agent.md` | DCF mesh agent design |
| `docs/dcf-minecraft.md` | DCF-Minecraft on the Paper server (plugin, datapack, sidecar, Bedrock `/connect`) |
| `docs/vpn-windscribe.md` | Windscribe setup, the Discord/Steam egress story, and the DNS tie-break |
| `docs/exsecutor-kernel-roadmap.md` | the Exsecutor/ring-0 agent-sandbox assessment and its dependency-ordered roadmap |
| `README.md` | the in-character satire (technical tables near the bottom are the source of truth) |

<!-- truth:claim
id: docs-count
kind: glob_count
glob: docs/*.md
min: 14
-->
`docs/` holds **at least** fourteen Markdown files, which is what the gate
checks: a floor, not an exact count, so adding a document never fails the
build and deleting one below the floor does. Raise the floor when you add a
doc that this table should never lose.
<!-- truth:end -->

## 15. Build & verification

```bash truth:ignore
# full evaluation + build (the actual build gate) — fresh-clone-minimal config
nix build .#nixosConfigurations.nixos.config.system.build.toplevel

# the maintainer's real machine — also pure, no --impure needed (§2)
nix build .#nixosConfigurations.nixos-asher.config.system.build.toplevel

# install ISO build
nix build .#iso

# closure YARA scan (matches any of modules/security/yara-rules/*.yar in every path of the closure)
nix build .#malwareScan

# MCP source audit (fails if any crate opens a socket outside ports-sec, or escapes its allowlist)
nix build .#mcp-self-audit

# docs drift gate (every truth:claim in AGENTS.md, docs/architecture.md, README.md holds; no KVM)
nix build .#trvthnvke-docs

# the Exsecutor screensaver: both somnium builds against exsecutor's goldens, the
# request encoder against its fixtures, and the real somnium|mpv pipeline (no KVM)
nix build .#screensaver-tests

# plugin runtime gates — all need KVM, tier2 needs *nested* KVM
nix build .#plugins-wx-enforcement   # the two W^X mirrors agree, on a booted kernel
nix build .#plugins-policy-refusal   # policy refuses at INSTALL time, not at load time
nix build .#plugins-signed-install   # an unprivileged user installs a signed plugin, and only a signed one
nix build .#plugins-tier1-runtime    # a real .so probes its own sandbox from inside
nix build .#plugins-tier2-runtime    # a self-JIT plugin gets W+X inside a microVM and only there

# P2P substituter gates — all boot a VM; two-node/swarm/peer-scope boot two
nix build .#p2p-substituter-protocol # real substitution through the P2P adapter
nix build .#p2p-signature-refusal    # the adapter never becomes a trust authority
nix build .#p2p-artifact-cache       # the local artifact cache is real and verified
nix build .#p2p-two-node             # a host whose only source is a peer gets the path
nix build .#p2p-swarm                # artifacts move over BitTorrent; small ones stay out
nix build .#p2p-no-peer-fallback     # no peers, and the build still works
nix build .#p2p-local-signing        # a host seeds what it BUILT; refused without the key
nix build .#p2p-peer-scope           # a peer key vouches only for the packages you named
nix build .#p2p-selftest             # the daemon's assertions, and that each fails when broken

# eval-only check (full toplevel is already in checks; slow gates left out)
nix flake check

# MCP workspace unit tests (per-crate allowlist + build-gate tests)
cd modules/mcp-servers && cargo test --workspace
```

### 15a. Docs drift gate — TrvthNvke

`AGENTS.md`, this file and `README.md` are **claim-gated**: each carries hidden
`truth:claim` blocks binding a sentence to something checkable in the tree, and
`nix build .#trvthnvke-docs` fails the moment the tree stops matching the
sentence. Upstream is [TrvthNvke](https://github.com/ALH477/TrvthNvke); this
tree pins the input, the package and the policy file as `trvthnvke`.

<!-- truth:claim
id: trvthnvke-badge
kind: file_exists
path: assets/trvthnvke-badge.svg
-->
`README.md` carries upstream's "gated by TrvthNvke" badge, **vendored** to
`assets/trvthnvke-badge.svg` rather than hot-linked. The file has no
`<image>`, no `@font-face` and no remote shield service in it, so it renders
offline and in a bare SVG viewer — and a `raw.githubusercontent.com` URL on
someone else's default branch is exactly the unpinned external fetch §13 says
not to add.
<!-- truth:end -->

A claim wraps the prose it governs:

```markdown truth:ignore
<!-- truth:claim
id: hosts
kind: file_contains
path: flake.nix
pattern: nixosConfigurations.nixos-optimus
-->
Hosts in `flake.nix`: `nixos` (primary), `nixos-asher` …
<!-- truth:end -->
```

<!-- truth:claim
id: docs-gate-entailment
kind: file_contains
path: .trvthnvke.toml
pattern: require_entailment
-->
Four properties of the policy in `.trvthnvke.toml` are easy to get wrong:

- **`command_mode = "off"`.** No Markdown in this repo may execute anything.
  Every claim is a file, directory, string, glob, heading or structured-data
  check — a pure read of the tree. That is what makes the gate safe on a
  hosted runner, which is why the eval lane runs it on every push *including
  from forks* (§5d's trust split).
- **`require_entailment = true`.** A claim's prose must actually mention the
  value it binds. You cannot bind a sentence to `flake.nix` and then write a
  sentence that never says `flake.nix`; the gate rejects it. This is what keeps
  a claim from decaying into a green checkbox with unrelated text above it.
- **`require_lock = true`.** Editing the policy invalidates `.trvthnvke.lock`.
  Re-pin with `trvthnvke lock` in the same change, or the gate refuses to run
  at all rather than running against an unpinned policy.
- **`coverage = "off"`, deliberately.** These are dense prose documents about a
  large tree, so the useful facts are bound *explicitly* rather than inferred
  from every path-shaped word in the file.
<!-- truth:end -->

Claim kinds: `file_exists`, `dir_exists`, `file_contains`, `glob_count`,
`json_pointer`, `toml_key`, `heading`, `rel_link`, `version_sync`,
`python_symbol`, `entrypoint`, `prose` — plus `command`, which policy disables
here. Beyond the inline claims, a `[[docs]]` entry may demand that named
headings survive and that every fence is either bound or marked `truth:ignore`
(`require_bound_fences`, on for `AGENTS.md` and this file).

**When a claim fails, the code moved: fix the sentence, do not delete the
claim.**

## 16. Hardware-specific notes

- `nixos-hardware`'s `framework-16-7040-amd` / `framework-13-7040-amd`
  profiles handle most AMD tuning; `fw-fanctrl` adds Framework-specific fan
  control, shared by both chassis (`custom.platform.framework = true`).
- `custom.platform.frameworkModel` ("13"/"16") only drives banner/display
  text; `custom.platform.hasDgpu` (default `true` when `gpu = "amd"`, `false`
  on the `nixos-fw13` host) gates the dGPU DRI_PRIME routing (Steam,
  Hyprland client apps) so an iGPU-only Framework 13 never gets pointed at a
  PCI device it doesn't have.
- The `usb-storage.quirks=:u` kernel param stops a USB audio patchbay
  thrash on `1022:15b9`.
- The platform module prints a green "You are based." banner to
  `/dev/console` at `sysinit.target` before the display manager — on any
  genuine Framework board (13 or 16).
- For Optimus hosts: fill in PCI bus IDs and the Intel/NVIDIA driver
  config in `hosts/optimus/hardware-configuration.nix`; the dGPU
  stays asleep until `nvidia-offload <cmd>` summons it. `hosts/framework13/`
  and `hosts/intel/` follow the same FILL-IN-UUID stub pattern.
- `nixos-generic` (`hosts/generic/hardware-configuration.nix`) is the hardware-neutral target: no
  nixos-hardware board module, `custom.platform.framework = false`, `gpu = "auto"`, nullable
  `dgpuPciId`/`rocmGfxOverride`, and `ahci` in the initrd. `custom.platform.gpu` also accepts
  `nvidia`, `amd-nvidia` and `auto`; `formFactor`, `battery` and `touchpad` default to `null`
  (unspecified). An ISO install of `nixos-generic` can carry `hosts/installed/platform.json`,
  which `installer/platform.nix` maps onto `custom.platform.*`.
- Idle power is 5–7 W via `power-profiles-daemon`, `amdgpu` tuning,
  `fw-fanctrl`, and clamshell scripts.
- The primary account is `custom.user.name` (default `"asher"`,
  `modules/user.nix`), not a literal scattered across the tree — forking
  this repo for another machine/user means changing that option (and
  `custom.user.sshAuthorizedKeys`), not grepping for a username.

## 17. Branding / palette

The desktop is themed as "DeMoD war room":

| Token | Value | Meaning |
|---|---|---|
| primary | `#00D4AA` | DCF online |
| alert | `#FF6B6B` | DCF offline |
| warning | `#FFE66D` | caution |
| background | `#1A1A2E` | dark |
| surface | `#16213E` | panel |
| text | `#EAEAEA` | body |

Six palettes cycle via `Super+F7` (`demod / vim / amber / purple / rose /
gold`); the `Super+F8` theme switcher rebuilds the colour stack. All
`home/apps/*` modules take a `theme`/palette argument so the same module
builds differently against different palettes.