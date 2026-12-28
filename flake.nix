{
  description = "Production NixOS – Framework 16 AMD with CachyOS/Zen kernel, DCF Stack, and DSP VM";

  inputs = {
    # Core nixpkgs — pinned to the current stable release (25.11).
    # nixpkgs-unstable stays available for cherry-picks via the `unstable` overlay.
    # Revert knob: point nixpkgs back at nixos-unstable if a package you need
    # hasn't landed in 25.11 and you don't want to use the overlay.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Determinate Systems enhancements
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/*";

    # Chaotic-Nyx - bleeding edge packages, pre-built CachyOS kernels & binary cache
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    # Hardware support
    nixos-hardware.url = "github:NixOS/nixos-hardware";

    # Apple Silicon / Asahi Linux support (M1/M2/M3 Macs, aarch64-linux)
    nixos-apple-silicon = {
      url = "github:tpwrules/nixos-apple-silicon";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Custom modules
    # Vendored + patched locally: upstream's update script is `set -e` +
    # `pipefail` and dies on `grep ":"` exit-1 whenever the feed has no IPv6
    # lines — which is always (spur-astrill-vpn is IPv4-only). 196/196 runs
    # had failed for exactly that reason, leaving the ipsets empty while the
    # service reported enabled. The vendored copy (modules/demod-ip-blocker)
    # uses a pure-awk v6 filter that exits 0 on no-match. Re-point at upstream
    # only once the grep-pipeline bug is fixed there.
    demod-ip-blocker.url = "path:./modules/demod-ip-blocker";
    minecraft.url = "path:./modules/minecraft";
    android-mirror = {
      url = "path:./modules/android-mirror";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # haven — self-hosted private chat (services.oligarchyHaven). AGPL-3.0 upstream,
    # built UNMODIFIED from an immutable release tag (never vendored). Opt-in,
    # defaults OFF, so like android-mirror it declares no always-on unit and
    # the ISO needs no mkForce. See modules/haven/README.md for the licence
    # posture (AGPL §13) and the sandbox.
    haven = {
      url = "path:./modules/haven";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # windscribe-app — the vendor Windscribe desktop client, helper daemon and
    # CLI (custom.windscribeApp). Repackaged from the upstream GPLv2 release
    # artifact, because upstream's own Linux build drives vcpkg against a
    # custom registry and FetchContent-clones wsnet at configure time, neither
    # of which a sandboxed Nix build can do. Opt-in, defaults OFF, and
    # mutually exclusive with custom.vpn. See modules/windscribe-app/README.md.
    windscribe-app = {
      url = "path:./modules/windscribe-app";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # oligarchy-vault — user-data encryption (custom.vault.*): age blobs,
    # fscrypt directories, gocryptfs overlays. Opt-in, defaults OFF, no
    # always-on unit, so the ISO needs no mkForce.
    #
    # NOT the secrets story: activation secrets stay on sops-nix
    # (custom.secrets / modules/secrets.nix) and disks stay on LUKS. This is
    # read-write USER data, which is also why it must stay out of .mcp.json.
    oligarchy-vault = {
      url = "path:./modules/oligarchy-vault";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secure Boot (opt-in via custom.secureBoot.enable). Tracks the default
    # branch for reliable locking; pin a release tag if you prefer.
    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home Manager for user-level configuration — pinned to the release branch
    # matching nixpkgs. HM master tracks unstable and will drift from 25.11.
    home-manager = {
      url = "github:nix-community/home-manager/release-25.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ISO generation
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secrets management
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Oligarchy Greeting - War Room TUI
    greeting.url = "path:./modules/greeting";

    # DeMoD Boot Intro Suite
    boot-intro.url = "path:./modules/boot-intro";

    # Blipply Assistant - AI Voice Assistant (as flake input)
    blipply-assistant.url = "path:./modules/blipply-assistant";

    # Scrollmapper — low-footprint scripture reader (Orthodox canon default)
    # with a boot-dialogue verse. Opt-in, defaults OFF; see
    # modules/scrollmapper/README.md and its own AUDIT.md.
    #
    # follows added here even though the module's own README snippet omits
    # it: without it this path subflake pins a SECOND nixpkgs and you build
    # two closures — the exact footgun every other path input in this file
    # avoids.
    scrollmapper = {
      url = "path:./modules/scrollmapper";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ArchibaldOS (github:ALH477/ArchibaldOS) — the DSP coprocessor guest's
    # roles: the NetJack2 manager, the DeMoD engine and the control bridge
    # (its nixosModules), and through its own `demod` input DeMoD's engine
    # packages. Only `dspGuestModules` below reads it.
    #
    # The lock pins the branch that carries those modules until they reach
    # ArchibaldOS's main, the same arrangement as `exsecutor` below. It
    # follows our nixpkgs, so the guest has one nixpkgs and DeMoD's engine
    # builds against nixos-25.11 (measured: demod-orchestrator, demod-rt and
    # demod-remote-bridge all build).
    archibaldos = {
      url = "git+https://github.com/ALH477/ArchibaldOS?ref=ccr-08f057a2-l4wyo1&shallow=1";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.chaotic.follows = "chaotic";
      inputs.nixos-hardware.follows = "nixos-hardware";
      inputs.nixos-generators.follows = "nixos-generators";
      # DeMoD itself comes from the `demod` input below, not from the
      # October branch ArchibaldOS still pins.
      inputs.demod.follows = "demod";
    };

    # DeMoD (github:ALH477/DeMoD) — the audio/DSP suite: demod-ui, DeMoD
    # Mixer, demod-rt and demod-orchestrator. Read as
    # `archibaldos.inputs.demod` by modules/demod/ and by the DSP guest
    # (dspGuestModules above), so every consumer sees this one pin.
    #
    # DeMoD's only GitHub Release, v0.1.0 (July 2026), is the standalone
    # demod-ui and shares no history with DeMoD's main, so the lock pins
    # main at 0c86ba6 (orchestrator-exsc on Exsecutor v0.4.0) instead.
    # Follows our nixpkgs, as ArchibaldOS's own demod input did, and our
    # `exsecutor` input, which is the same v0.4.0 commit DeMoD pins, so the
    # lock keeps a single `exsecutor` node for it.
    demod = {
      url = "github:ALH477/DeMoD/0c86ba6a780cb6eb68438f720c169a82bfbec18d";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.exsecutor.follows = "exsecutor";
    };

    # VM Manager - Hybrid VM management
    vm-manager.url = "path:./vm-manager";

    # Dedicated MCP servers — one Rust process per OS aspect + the
    # `ports-sec` auditor. See `docs/mcp-servers-roadmap.md`. Replaces the
    # legacy monolithic Python `oligarchy-mcp` server.
    mcp-servers.url = "path:./modules/mcp-servers";

    # DSP Coprocessor Control — TUI/CLI for ArchibaldOS DSP VM
    dsp-ctl.url = "path:./modules/dsp-ctl";

    # oligarchy-forge — sandboxed coding-agent runner (TOML schema ->
    # generated flake.nix -> nix build -> podman/docker run). See
    # docs/oligarchy-forge-roadmap.md for the full design + living roadmap.
    oligarchy-forge.url = "path:./modules/oligarchy-forge";

    # oligarchy-plugins — the tiered sandboxed plugin runtime (custom.plugins.*)
    # and the foundation the FX Bazaar is meant to sit on: one WIT ABI across
    # three tiers, with W^X decided per plugin instead of per machine. STAGED —
    # only tier 0 is wired, on the workstation host below. Staging plan and
    # per-stage gates: docs/plugins-roadmap.md.
    #
    # A *read-write* runtime, same category as oligarchy-forge and dsp-ctl, so
    # like them it must stay out of the read-only MCP surface (.#mcp-self-audit
    # fails the build if it lands in .mcp.json).
    oligarchy-plugins = {
      url = "path:./modules/oligarchy-plugins";
      inputs.nixpkgs.follows = "nixpkgs";
      # Only the sub-flake's devShell uses rust-overlay, and nothing here
      # evaluates that; following an existing pin keeps it out of the lock's
      # fetch set rather than adding a sixth distinct rust-overlay rev.
      inputs.rust-overlay.follows = "mcp-servers/rust-overlay";
    };

    # oligarchy-p2p — the P2P substituter: a loopback Nix binary-cache adapter
    # that lets Nix obtain NARs over a peer transport without Nix being patched
    # and without weakening its trust model. STAGED — stage 1 is a verifying
    # pass-through proxy with no transport yet, wired on the workstation host
    # below and DISABLED by default there. Staging plan, gates and the measured
    # facts the design rests on: docs/p2p-substituter-roadmap.md.
    #
    # Read-write and network-facing, same category as oligarchy-forge and
    # oligarchy-plugins, so like them it must stay out of the read-only MCP
    # surface (.#mcp-self-audit fails the build if it lands in .mcp.json).
    oligarchy-p2p = {
      url = "path:./modules/oligarchy-p2p";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Reliquary — cold-storage preservation (tarball + checksum + PAR2)
    # across duplicated USB mirrors and CD-R. Opt-in, defaults OFF
    # (services.reliquary.enable). Read-write and can format raw block
    # devices / burn optical media, same category as oligarchy-forge and
    # oligarchy-vault, so it must stay out of the read-only MCP surface —
    # its `reliquary mcp` stdio server is NOT wired into .mcp.json, on
    # purpose: its own docs/ADVERSARY_REVIEW.md documents that server as
    # unauthenticated and root-equivalent for media. See
    # modules/reliquary/README.md and docs/ADVERSARY_REVIEW.md.
    reliquary = {
      url = "path:./modules/reliquary";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # warroom — the Oligarchy War Room: a Rust/Ratatui unified command center
    # over DSP, mesh, perimeter, AI and forge, driving the same `oligarchy-ctl`
    # action registry the bash control center uses rather than forking it.
    # Opt-in (`custom.warroom.enable`), defaults off.
    #
    # A *read-write* user tool, same category as oligarchy-forge and dsp-ctl, so
    # like them it must stay out of the read-only MCP surface (.#mcp-self-audit
    # fails the build if it lands in .mcp.json).
    warroom = {
      url = "path:./modules/warroom";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # DCF-Talk — decentralized voice + text over the 17-byte DeModFrame.
    # Off by default (services.demod-talk.enable); see modules/demod-talk/README.md.
    # Plaintext by design, so the module REQUIRES a WireGuard interface.
    demod-talk.url = "path:./modules/demod-talk";

    # DeMoD Voice - Local TTS and Voice Cloning
    demod-voice.url = "path:./modules/demod-voice";

    # DeMoD Communication Framework / HydraMesh — the mesh protocol, codec and
    # modem stack the DCF services are built on. A HARD REQUIREMENT of the
    # distro (see ./modules/hydramesh.nix), not an optional add-on: it supplies
    # the `hydramesh`, `dcf` and hydramodem CLIs that the `hydramesh` MCP aspect
    # shells out to.
    #
    # Consumed as a real flake (packages + apps). Deliberately NOT `follows`-ing
    # our nixpkgs: HydraMesh pins nixpkgs-faust to nixos-24.05 for the Faust
    # 2.72.14 ABI and tracks nixos-unstable for the rest, while we are on
    # nixos-25.11. Forcing a follow breaks its Faust/SBCL builds.
    hydramesh.url = "github:ALH477/HydraMesh";

    # nnnvim — the maintainer's Neovim configuration, packaged (custom.nnnvim.*).
    #
    # Consumed as a real flake (packages + nixosModules). Deliberately NOT
    # `follows`-ing our nixpkgs, same reasoning as hydramesh above: nnnvim needs
    # neovim 0.12 for `vim.pack`, `vim._core.ui2`, `:restart` and the
    # runtime-bundled `nvim.undotree`, and nixos-25.11 ships 0.11.7 and has no
    # `vimPlugins.eldritch-nvim` attribute at all. Our `nixpkgs-unstable` pin is
    # no help either — it is on 0.11.6. Forcing a follow fails eval outright.
    # The nixosModule resolves the package from nnnvim's OWN nixpkgs, so this
    # costs one extra nixpkgs eval and nothing else.
    #
    # The BRANCH is load-bearing. nnnvim's default branch is `master`, which
    # carries the Neovim config and no `flake.nix`; the packaging lives on
    # `nix-flake`. A bare `github:ALH477/nnnvim` therefore resolves to a
    # revision with no flake in it and fails with `path '...flake.nix' does not
    # exist` — and because that is an input-resolution failure, it takes out
    # EVERY flake command in this repo, `nix flake show`, `nix flake lock` and
    # the whole eval lane included, not just the editor. Drop the ref only once
    # the packaging is on the default branch.
    nnnvim.url = "github:ALH477/nnnvim/nix-flake";

    # Community YARA ruleset — pinned so the Malware Shield build gate
    # (packages.malwareScan) scans the closure with deterministic, offline
    # rules. We consume .yar files only, no flake outputs.
    yara-rules = {
      url = "github:Yara-Rules/rules";
      flake = false;
    };

    # TrvthNvke — claim-verified Markdown (github:ALH477/TrvthNvke). AGENTS.md,
    # docs/architecture.md and README.md carry hidden `truth:claim` blocks that
    # bind a sentence to a file, directory or string in this tree; the
    # `trvthnvke-docs` package fails when the tree stops matching the sentence.
    # Policy in .trvthnvke.toml, pinned by .trvthnvke.lock. Pure stdlib Python,
    # so following our nixpkgs costs nothing and avoids a second closure.
    trvthnvke = {
      url = "github:ALH477/TrvthNvke";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Exsecutor (github:ALH477/exsecutor) — the capability-typed systems
    # language whose `packages.somnium` is the screensaver engine behind
    # custom.screensaver (modules/screensaver/). Deliberately NOT following
    # our nixpkgs: the compiler's build closure is exactly fasmg (exsecutor's
    # spec §18.1), and exsecutor's reproducibility figures are measured
    # against its own nixos-unstable pin, so we take that pin rather than
    # substitute a different fasmg under it. Lazy: nothing fetches it unless
    # custom.screensaver is enabled or .#screensaver-tests is built.
    #
    # The lock pins the commit that added examples/somnium/ on exsecutor's
    # claude/executor-screensaver-engine-vr1ka5 branch. Until that lands on
    # exsecutor's main, `nix flake update exsecutor` moves to a main with no
    # packages.somnium and evaluation fails loudly naming it.
    exsecutor.url = "github:ALH477/exsecutor";

    # Velocitty (github:valvesky/velocitty) — the CPU-rendered X11 terminal
    # behind custom.terminal.system, the terminal that gets a window when a
    # system/admin command needs to be visible (modules/terminal/). Kitty stays
    # the interactive default; see modules/terminal/README.md.
    #
    # Source-only (`flake = false`): upstream ships no flake outputs, so
    # modules/terminal/velocitty.nix builds it from this tree. Pinned by
    # rev + narHash like every other external source here. Lazy: nothing
    # fetches it unless custom.terminal.velocitty is enabled or .#velocitty /
    # .#velocitty-tests is built.
    velocitty = {
      url = "github:valvesky/velocitty";
      flake = false;
    };

    # xpadneo (github:atar-axis/xpadneo) — the Bluetooth Xbox pad driver, as a
    # SOURCE input rather than the nixpkgs package, for two reasons.
    #
    # First, nixpkgs' xpadneo derivation installs the kernel module and nothing
    # else: its setSourceRoot points at hid-xpadneo/src, one directory below
    # upstream's etc-udev-rules.d/, and installTargets is `modules_install`
    # alone. Upstream installs its udev rules from a dkms.post_install hook that
    # a Nix build never runs, so the rules were simply absent — and one of them,
    # 70-xpadneo-disable-hidraw.rules, is what stops SDL's HIDAPI backend
    # claiming a pad through its raw hidraw node instead of xpadneo's translated
    # evdev stream. Without it a pad bonds, binds, logs a flawless probe and
    # delivers nothing to games. modules/gamepad-bluetooth/ installs both rules
    # from this tree.
    #
    # Second, nixos-25.11 pins 0.9.7, whose rules trigger on `ACTION=="add"`;
    # 0.10 widened them to `ACTION!="remove"`, and under systemd 258 the narrow
    # form lets the first connect work while reconnects fall back to hidraw.
    #
    # Pinned to a tag here rather than fetched inside the module, per the "pin
    # via flake inputs, not ad-hoc fetches" rule in AGENTS.md. Lazy: nothing
    # fetches it unless custom.gamepadBluetooth is enabled. Delete this input
    # and go back to config.boot.kernelPackages.xpadneo once nixpkgs stable
    # ships >= 0.10.4 WITH the udev rules packaged — the version alone is not
    # enough, the rules are the point.
    xpadneo-src = {
      url = "github:atar-axis/xpadneo/v0.10.4";
      flake = false;
    };

    # Zig 0.16 for the velocitty build, and for nothing else. Velocitty's
    # build.zig.zon sets `minimum_zig_version = 0.16.0`, and zig refuses a
    # build outright below it. Our nixos-25.11 pin and the nixpkgs-unstable
    # pin BOTH cap at zig 0.15.2, so neither can build it.
    #
    # A third, narrowly-scoped nixpkgs is cheaper than moving the
    # nixpkgs-unstable input, which configuration.nix's `unstable` overlay
    # cherry-picks from all over the tree — bumping it to reach one compiler
    # would move every one of those packages too. This pin is reached ONLY as
    # `inputs.nixpkgs-zig` from modules/terminal/, for zig_0_16 and its setup
    # hook, and zig is a nativeBuildInput: it never enters a system closure.
    nixpkgs-zig.url = "github:NixOS/nixpkgs/e158d9ed9b51c98974c5e66e1ba1c9e0255fecaa";

    # Backplane (github:BackplaneWorks/Backplane) — open-source workspace for
    # agentic hardware development (KiCad, SolidCraft, FreeCAD, GPUI desktop
    # app + local hub). Upstream ships no flake.nix; we pin the v0.17.3 tag
    # as a source input and repackage the official MIT-licensed Linux native
    # release archive in modules/backplane/package.nix. Opt-in by default
    # (`custom.backplane.enable = false`).
    backplane = {
      url = "github:BackplaneWorks/Backplane/v0.17.3";
      flake = false;
    };
  };

  outputs =
    { self
    , nixpkgs
    , nixpkgs-unstable
    , chaotic
    , determinate
    , nixos-hardware
    , nixos-apple-silicon
    , demod-ip-blocker
    , demod-talk
    , minecraft
    , android-mirror
    , windscribe-app
    , greeting
    , boot-intro
    , blipply-assistant
    , scrollmapper
    , home-manager
    , nixos-generators
    , sops-nix
    , vm-manager
    , dsp-ctl
    , oligarchy-forge
    , oligarchy-plugins
    , oligarchy-p2p
    , oligarchy-vault
    , reliquary
    , haven
    , warroom
    , demod-voice
    , mcp-servers
    , hydramesh
    , nnnvim
    , yara-rules
    , trvthnvke
    , archibaldos
    , ...
    } @ inputs:

    let
      system = "x86_64-linux";

      # Shared pkgs configuration
      # allowBroken removed: it silently lets known-broken packages into the
      # closure on a production machine. Override per-package if ever needed.
      pkgsConfig = {
        allowUnfree = true;
        permittedInsecurePackages = [ ];
      };

      # Evaluation pkgs for ISO generation
      pkgs = import nixpkgs {
        inherit system;
        config = pkgsConfig;
      };

      # Common specialArgs passed to all modules
      specialArgs = {
        inherit inputs nixpkgs-unstable chaotic;
        inherit vm-manager dsp-ctl oligarchy-forge mcp-servers hydramesh;
        inherit nnnvim;
        inherit demod-talk oligarchy-vault reliquary haven;
      };

      # ════════════════════════════════════════════════════════════════════════
      # The DSP coprocessor guest (modules/dsp-guest.nix), built FROM the host
      # that boots it. The guest's addresses, MAC, ports, rate, period and ssh
      # keys are the host's custom.vm.dsp values (and custom.user keys), so
      # the two halves cannot disagree, and a host-side option is never a
      # setting that silently does nothing to the guest.
      # ════════════════════════════════════════════════════════════════════════
      dspGuestModules = [
        archibaldos.nixosModules.netjack
        archibaldos.nixosModules.demod-engine
        archibaldos.nixosModules.dsp-control-bridge
        { archibald.engine.packages = archibaldos.inputs.demod.packages.${system}; }
        ./modules/dsp-guest.nix
      ];
      dspGuestFor = config:
        let
          d = config.custom.vm.dsp;
          r = d.network.routed;
        in
        {
          network = d.network.mode;
          address = r.guestAddress;
          hostAddress = r.hostAddress;
          prefixLength = r.prefixLength;
          mac = r.guestMac;
          netjack = d.archibaldOS.netjack.enable;
          netjackPort = d.archibaldOS.netjack.port;
          sampleRate = d.archibaldOS.netjack.sampleRate;
          period = d.archibaldOS.netjack.bufferSize;
          authorizedKeys = config.custom.user.sshAuthorizedKeys;
        };
      # `qcow-efi`, NOT `qcow`: the host boots it under OVMF, and the image it
      # replaced had no EFI system partition — OVMF found nothing, fell
      # through to PXE, and sat in the netboot loop. A BIOS image here
      # silently reproduces exactly that failure.
      mkDspImage = guest: nixos-generators.nixosGenerate {
        inherit system;
        format = "qcow-efi";
        modules = dspGuestModules ++ [{ oligarchy.dspGuest = guest; }];
      };

      # ════════════════════════════════════════════════════════════════════════
      # Shared module set — single source of truth for system AND ISO.
      # configuration.nix sets services.ollamaAgentic and the ISO overrides
      # networking.firewall.strictEgress; the modules that
      # DECLARE those options must therefore be present in every evaluation that
      # includes configuration.nix, or eval fails with "option does not exist".
      # Previously the ISO list omitted them — that's why the ISO didn't build.
      # ════════════════════════════════════════════════════════════════════════
      commonModules = [
        # Package configuration
        { nixpkgs.config = pkgsConfig; }

        # Third-party modules (board-specific hardware modules live per-host below)
        chaotic.nixosModules.default
        determinate.nixosModules.default
        sops-nix.nixosModules.sops
        demod-ip-blocker.nixosModules.default
        demod-talk.nixosModules.demod-talk

        # Hardware platform abstraction (custom.platform.{gpu,cpu,framework,...}).
        # Per-host modules set the gpu/cpu; default is the Framework 16 AMD config.
        ./modules/platform.nix

        # Primary-account identity (custom.user.name / .sshAuthorizedKeys).
        # Declared before configuration.nix and the modules that consume it.
        ./modules/user.nix

        # custom.locale.* — the single source for language, timezone, keyboard
        # and fonts. Same reason it sits here as platform.nix and user.nix:
        # configuration.nix and home/ both SET/read these, so the declarations
        # must come first. Every sink is mkDefault and every default equals
        # today's value, so a fresh clone is unchanged by its presence.
        ./modules/locale.nix

        # custom.desktopFeatures.* — makes home/home.nix's feature set
        # (enableDev/enableGaming/enableAudio/enableDCF/enableScratchpads/
        # enablePersonalApps) a real, overridable option instead of a
        # hardcoded home-manager let-binding. Declared before configuration.nix
        # and home/home.nix, both of which consume it.
        ./modules/desktop-features.nix

        # Local modules - order matters! Options must be defined before config uses them
        # Boot intro options (single module; TUI/API/StreamDB stubs were removed)
        boot-intro.nixosModules.boot-intro

        # Blipply integration (defines oligarchy.blipply options)
        ./modules/blipply-integration.nix

        # Dedicated MCP servers (custom.mcpServers.*) — replaces the legacy
        # ./modules/oligarchy-mcp.nix. Order is important: the options stay
        # alphabetically grouped with the other local modules.
        mcp-servers.nixosModules.default

        # HydraMesh / DCF SDK CLIs (custom.hydramesh.*). Declared before
        # configuration.nix like the other option-providing local modules.
        # Unlike most custom.* features this one defaults to ON — HydraMesh is a
        # requirement of the distro, not an opt-in.
        ./modules/hydramesh.nix

        # Main configuration (uses options defined above).
        # Note: configuration.nix itself imports modules/audio.nix and the three
        # dcf-*.nix modules, so those travel with it. hardware-configuration.nix
        # and the nixos-hardware board module are per-host (see below).
        ./configuration.nix
        ./modules/kernel.nix
        ./modules/personas.nix
        ./modules/dsp-rigs.nix

        # Tailnet-only Paper server with Geyser/Floodgate crossplay
        # (services.oligarchyMinecraft). In commonModules rather than on one
        # host because it is opt-in anywhere; it defaults OFF, so unlike
        # custom.hydramesh it needs no mkForce in the ISO block below.
        ./modules/minecraft-server.nix
        # USB scrcpy phone-mirror (custom.androidMirror). Opt-in, defaults OFF,
        # so the ISO needs no mkForce. See modules/android-mirror/README.md.
        android-mirror.nixosModules.default
        # Haven self-hosted chat (services.oligarchyHaven). Opt-in, defaults OFF, no
        # always-on unit, so the ISO needs no mkForce. AGPL-3.0 upstream built
        # unmodified; see modules/haven/README.md.
        haven.nixosModules.default

        # Windscribe vendor client (custom.windscribeApp). Opt-in, defaults
        # OFF, and an assertion refuses to run alongside custom.vpn — both take
        # the default route. Read-write and network-facing, so like
        # oligarchy-forge it stays out of the MCP surface.
        windscribe-app.nixosModules.default
        # User-data encryption (custom.vault.*): age blobs, fscrypt dirs,
        # gocryptfs overlays. Opt-in, defaults OFF — like android-mirror it
        # declares no always-on unit, so the ISO needs no mkForce. Turn it on
        # in configuration.nix or ~/.config/oligarchy/local.nix; see
        # modules/oligarchy-vault/README.md and example-local.nix.
        oligarchy-vault.nixosModules.default

        # Reliquary — cold-storage USB/CD-R preservation (services.reliquary.*).
        # Opt-in, defaults OFF: with enable = false this adds no automount, no
        # package, no tmpfiles rules, so no ISO mkForce needed. NOT part of the
        # MCP surface — see the flake input comment above and
        # modules/reliquary/docs/ADVERSARY_REVIEW.md for the residual risks
        # (label-based USB detection, unauthenticated destructive MCP tools)
        # before enabling this anywhere real data will touch it.
        reliquary.nixosModules.default

        # oligarchy-archive — pack a path with oligarchy-vault, then ingest it
        # into reliquary (custom.archive.enable). Opt-in, defaults OFF, no
        # ISO mkForce needed. On-demand CLI only: no timer, no service, and it
        # stops at ingest — pushing to USB / burning a CD-R stays manual. See
        # modules/oligarchy-archive.nix.
        ./modules/oligarchy-archive.nix

        # custom.mounts — UUID/PARTUUID-pinned volumes and the swapfiles that
        # live on them. A plain path module: it has no package and no source
        # tree, so there is nothing for a sub-flake to pin. Opt-in, defaults
        # OFF, and with `volumes = { }` it emits no fileSystems entry, no unit,
        # no tmpfiles rule and no swapDevices entry, so no ISO mkForce is
        # needed. Plain `fileSystems` stays correct for anything that is
        # neither removable nor a swap target — see the banner comment in
        # modules/mounts.nix for the two things it cannot do.
        ./modules/mounts.nix

        # custom.gc — the garbage collector. A plain path module: no package,
        # no source tree. Opt-in, defaults OFF, and with `enable = false` it
        # emits no unit, no timer and no package, so no ISO mkForce is needed.
        # It REPLACES the unconditional weekly `nix-gc-generations` timer that
        # used to sit in configuration.nix: that one named the system profile
        # only, so it could never reach the user generations or the `result*`
        # gcroots that were actually pinning the store. `dryRun` defaults TRUE
        # and `oligarchy-gc run` refuses until it is turned off. Deliberately
        # kept off the MCP surface — see the banner in modules/gc.nix.
        ./modules/gc.nix

        # custom.screensaver — the Exsecutor screensaver (somnium, from the
        # exsecutor input) behind a hypridle listener. Opt-in, defaults OFF:
        # with enable = false it adds no package and no unit, and
        # home/hyprland/default.nix adds no listener, so no ISO mkForce. See
        # modules/screensaver/README.md.
        ./modules/screensaver

        # custom.terminal — the interactive terminal (kitty, unchanged) and the
        # SYSTEM terminal, the one an admin action pops when it needs a visible
        # window: the GUI path that runs `sudo nixos-rebuild switch`. One
        # wrapper, `oligarchy-system-term`, is the single interposition point
        # for the ~20 call sites that each used to name kitty in one of four
        # languages. custom.terminal.velocitty.enable (opt-in, default OFF) is
        # what moves where the wrapper points.
        #
        # The wrapper is UNCONDITIONAL on purpose: with velocitty off,
        # custom.terminal.system.package defaults to
        # custom.terminal.user.package (kitty), so this adds one ~1 KB script
        # over a package already in the image, no unit and no timer -- hence no
        # ISO mkForce. The velocitty and nixpkgs-zig inputs are reached only
        # from custom.terminal.velocitty.package's option default, the pattern
        # modules/screensaver uses for exsecutor, so a disabled host fetches
        # neither. .#terminal-contract proves both halves.
        # See modules/terminal/README.md.
        ./modules/terminal

        # custom.companions — the WireGuard hub and `oligarchy-companion`, for
        # commanding ArchibaldOS companion machines (an older laptop or tablet
        # running JACK, driven through dsp-ctl). Opt-in, defaults OFF; disabled
        # it emits nothing, so no ISO mkForce. Read-write and it reaches other
        # machines, so it stays off the MCP surface. See
        # modules/companions/README.md.
        ./modules/companions

        # lanzaboote (opt-in via custom.secureBoot), imported here rather than
        # from modules/secure-boot.nix so the module stack also evaluates when
        # its arguments arrive through _module.args (nixosModules.default).
        inputs.lanzaboote.nixosModules.lanzaboote
        ./modules/secure-boot.nix
        ./modules/agentic-local-ai.nix
        # oligarchy-mcp.nix removed — replaced by mcp-servers.nixosModules.default
        ./modules/secrets.nix
        ./modules/security/strict-egress.nix
        # Windscribe over WireGuard (custom.vpn). Opt-in, defaults OFF, and
        # ON DEMAND even when enabled — nothing starts at boot. Must come after
        # strict-egress and ip-blocklists, whose allow.* lists it writes into.
        # See docs/vpn-windscribe.md.
        ./modules/security/dcf-spa-gate.nix
        ./modules/security/ip-blocklists.nix
        ./modules/vpn.nix
        ./modules/security/hardening.nix
        ./modules/security/malware-shield.nix
        ./modules/security/security-cli.nix
        ./modules/cpu-security.nix
        ./modules/security/cpu-firmware-hardening.nix
        greeting.nixosModules.greeting

        # Blipply Assistant - AI Voice Assistant (integrated from local source)
        blipply-assistant.nixosModules.default

        # Scrollmapper — scripture reader + boot-dialogue verse
        # (custom.scrollmapper.*). Opt-in, defaults OFF, no always-on unit
        # beyond the boot-dialogue oneshot itself gated by bootDialogue.enable
        # (which only fires when custom.scrollmapper.enable is set) — no ISO
        # mkForce needed. See modules/scrollmapper/README.md and AUDIT.md.
        scrollmapper.nixosModules.scrollmapper

        # VM Manager - Hybrid VM management
        vm-manager.nixosModules.quickemu-vm
        vm-manager.nixosModules.dsp-vm
        # Reproducible DSP coprocessor guest image (built lazily only when
        # custom.vm.dsp.enable = true) wired for every target, mkInstalled,
        # and nixosModules.default consumers.
        ({ config, lib, ... }: {
          custom.vm.dsp.archibaldOS.diskImage = lib.mkDefault (mkDspImage (dspGuestFor config));
        })

        # DSP Coprocessor Control — TUI/CLI tool
        dsp-ctl.nixosModules.dsp-ctl

        # oligarchy-forge — sandboxed coding-agent runner (custom.oligarchyForge.*)
        oligarchy-forge.nixosModules.default

        # warroom — the Oligarchy War Room TUI (custom.warroom.*). Defaults off;
        # with enable = false it adds no package, no unit and no session
        # variable, so the ISO needs no mkForce for it.
        warroom.nixosModules.default

        # DeMoD Voice - Local TTS and Voice Cloning
        ./modules/demod-voice/nixos-module.nix

        # nnnvim — Neovim 0.12 + the maintainer's config, Nix-pinned
        # (custom.nnnvim.*). Module defaults off; configuration.nix turns it
        # on for installed hosts, so the ISO mkForce-disables it.
        nnnvim.nixosModules.default

        # Backplane — agentic hardware development workspace (custom.backplane.*).
        # Opt-in, defaults off, so hosts and the live ISO incur zero extra closure.
        ./modules/backplane/default.nix

        # NOT imported: the DSP VM this file used to gesture at is already
        # built, in full, by `vm-manager.nixosModules.dsp-vm` (option
        # `custom.vm.dsp`) — VFIO, OVMF, hugepages, RT scheduling, the NETJACK
        # and JACK bridges. modules/archibaldos-dsp-vm.nix is an older, smaller
        # take on the same hardware, and importing it would declare a SECOND
        # unit claiming the same xHCI functions; whichever started first would
        # win and the loser would fail with a device-busy error that reads like
        # a hardware fault. The guest image is `nix build .#dsp-vm-qcow`, wired
        # into `custom.vm.dsp.archibaldOS.diskImage` below.
        # ./modules/archibaldos-dsp-vm.nix
      ];

      # Home Manager integration (system only — the ISO's live user is created by
      # the installer profile, not by HM). Shared by every host.
      hmModule = { config, ... }: {
        imports = [ home-manager.nixosModules.home-manager ];
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          backupFileExtension = "hm-backup";
          users.${config.custom.user.name} = import ./home/home.nix;
          extraSpecialArgs = specialArgs // { primaryUsername = config.custom.user.name; };
        };
      };

      # Architecture-aware host builder: x86_64-linux keeps the exact
      # commonModules list (including chaotic-nyx); aarch64-linux drops
      # chaotic.nixosModules.default (x86_64 CachyOS kernels/overlays).
      commonModulesFor = hostSystem:
        if hostSystem == "x86_64-linux" then commonModules
        else builtins.filter (m: m != chaotic.nixosModules.default) commonModules;

      mkHostFor = hostSystem: hostModules: nixpkgs.lib.nixosSystem {
        system = hostSystem;
        inherit specialArgs;
        modules = (commonModulesFor hostSystem) ++ [ hmModule ] ++ hostModules;
      };

      mkHost = mkHostFor system;

      # Installer-only helper: detects Framework 13 vs 16 (or neither) via DMI,
      # suggests the matching `nixosConfigurations.*` target, walks through
      # `nixos-generate-config` for the real disk UUIDs, and offers to check/
      # apply pending Framework BIOS/EC firmware updates via fwupd/LVFS before
      # install. Read-only aside from the opt-in `fwupdmgr update` step; never
      # runs automatically. See README.md's "Pick Your War Machine" section.
      oligarchyHwDetect = pkgs.writeShellScriptBin "oligarchy-hw-detect" ''
        export PATH="${pkgs.pciutils}/bin:$PATH"
        exec ${pkgs.python3}/bin/python3 ${./installer/hw-detect.py} "$@"
      '';

      # Locale adoption tool (stage 2 of docs/localization-roadmap.md): reads
      # the /etc/locale.conf, /etc/vconsole.conf and /etc/localtime a stock
      # install left behind and writes the matching custom.locale.* into
      # ~/.config/oligarchy/local.nix — the override channel that already
      # exists, merged rather than clobbered. Installed onto the ISO below
      # next to oligarchy-hw-detect, and `nix run .#oligarchy-adopt`-able on an
      # already-installed system.
      oligarchyAdopt = pkgs.callPackage ./modules/locale/adopt.nix { };

      # ── Install targets ────────────────────────────────────────────────────
      # The four laptops, as data: the nixos-hardware board modules, the
      # hardware scan, the host name, and everything else. `mkTarget` makes the
      # nixosConfigurations below from them, in the module order they always
      # had (the drvPaths did not move when this was introduced). The
      # installer (installer/, docs/installer.md) offers the same targets and
      # swaps `hardware` for the scan of the machine it is installing on, and
      # `hostName` for the one the user typed: `mkInstalled`.
      installTargets = {
        nixos = {
          name = "Framework 16 (AMD 7040)";
          description = "Framework Laptop 16, AMD Ryzen 7040, with or without the expansion-bay GPU. The primary target: plugin runtime, P2P substituter and the DSP VM are wired here.";
          board = [
            nixos-hardware.nixosModules.framework-16-7040-amd
          ];
          hardware = ./modules/hardware-configuration.nix;
          hostName = "nixos";
          modules = [

            # mkDefault on `gpu`, and only on `gpu`. The control center's
            # build_fragment() (home/apps/control-center/oligarchy-ctl.sh) emits
            # `custom.platform.gpu = "..."` at NORMAL priority into state.nix, so
            # a host that also pins it at normal priority turns every `oligarchy-
            # ctl gpu-*` action into "conflicting definition values" — the gpu
            # verbs have never been able to work. (kernel-* and persona-* are
            # fine: both of their sinks are already mkDefault.)
            #
            # It is fixed here rather than left alone because hosts/asher moved
            # state.nix INTO the flake tree: the clash used to be reachable only
            # on an `--impure` run, and now it would break the ordinary pure daily
            # rebuild. `cpu`/`framework` stay pinned — nothing writes them, and
            # they are statements of fact about the chassis.
            #
            # Safe for the downstream readers: `hasDgpu`'s default is computed
            # from the RESOLVED value of `gpu` (modules/platform.nix:106), as is
            # `displayGpu`'s from `hasDgpu`, and the two assertions there read the
            # resolved values too — mkDefault changes which definition wins, not
            # what anything sees afterwards.
            { custom.platform = { gpu = nixpkgs.lib.mkDefault "amd"; cpu = "amd"; framework = true; }; }

            # Tiered plugin runtime — STAGE 1 (tier 0 only), and this is the only
            # host that gets it. The other three and the ISO are untouched;
            # `custom.plugins.enable` defaults to false, so nothing to force off.
            #
            # These settings are the shipped-instrument posture, not a development
            # relaxation, and a stage rig keeps them permanently. allowedTiers is
            # not merely a runtime refusal either: the module derives the plugind
            # package from it, so on a wasm-only host libloading, mlua and the
            # vendored LuaJIT are not in the closure at all. requireSignature with
            # no keys yet means nothing can be registered — which is the intent
            # here: the runtime is present, the registry is shut.
            #
            # Staging plan, per-stage gates and known gaps: docs/plugins-roadmap.md
            # nixosModules.default rather than .plugins: it adds microvm.nix's host
            # module, which tier 2 needs and which the other three hosts have no use
            # for. custom.plugins asserts on the difference rather than silently
            # doing nothing if you get it wrong.
            oligarchy-plugins.nixosModules.default
            ({ config, ... }: {
              custom.plugins = {
                enable = true;

                # Stage 3: tier 1. Native and Lua plugins run under bwrap +
                # Landlock + seccomp, which is what makes CLAP/LV2/Faust-native DSP
                # possible on a sub-millisecond guitar path where the Wasm boundary
                # is measurable. This is the WORKSTATION only — a stage rig or a
                # shipped instrument keeps [ "wasm" ] and allowSelfJit = false,
                # because there it is running plugins somebody else wrote.
                allowedTiers = [ "wasm" "native" "lua" "microvm" ];

                # W^X is enforced: a plugin declaring jit = "self" is refused
                # unless it is routed through tier 2 (microvm), where W+X lives
                # inside the guest kernel, not the host. The previous posture
                # (allowSelfJit = true) let a signed plugin hold W+X pages on the
                # host — a real concession, since the seccomp filter's MDWE
                # escape is bypassable via memfd dual-mapping (see
                # docs/plugins-roadmap.md). Manifest validation already refuses
                # untrusted + jit=self outside tier 2; this closes the remaining
                # host-side path. A plugin that genuinely needs self-JIT must be
                # declared (declaredPlugins) so it lands in a microVM.
                allowSelfJit = false;

                # Tightened now that native code can load: refuse a manifest that
                # only claims "untrusted". Read it as a filter on a claim rather
                # than a boundary — see the option docs — but combined with
                # requireSignature it means an author put their name to it.
                minTrust = "trusted";

                # Stage 4: tier 2. A microVM guest is the only honest place for a
                # plugin that is BOTH untrusted and ships its own code generator —
                # manifest validation refuses that combination outside tier 2
                # precisely because no host-side mitigation of W+X memory you did
                # not write is truthful.
                #
                # Note the asymmetry with the other tiers: a tier 2 plugin cannot be
                # installed imperatively. The guest needs a closure and building one
                # is a rebuild, so tier 2 plugins arrive through declaredPlugins.
                # That is a real limitation of the tier, not an oversight.
                microvm.enable = true;
                microvm.hypervisor = "cloud-hypervisor";

                requireSignature = true;

                # Stage 2: this account can ask the supervisor for a
                # signature-checked install without being root and — the point —
                # without being in nix.settings.trusted-users, which per the Nix
                # manual is root-equivalent and would make the checking moot.
                #
                # `substituters`/`trustedPublicKeys` stay empty until a signed
                # cache actually exists (see docs/plugins-roadmap.md § stage 2).
                # Until then the only installable thing is a locally signed store
                # path, which is exactly as verified.
                installers = [ config.custom.user.name ];
              };
            })

            # ── P2P substituter — STAGE 2, still not switched on ────────────────
            # The module is imported here and nowhere else: the other three hosts
            # and the ISO never see the option, so nothing needs a mkForce disable.
            #
            # Stage 1 shipped this off because a pass-through narinfo described
            # bytes we did not control, and Nix caches a narinfo for thirty days —
            # so an upstream re-compression made the adapter 404 for a month. THAT
            # REASON IS GONE. Stage 2 serves the canonical uncompressed NAR, so
            # every transport field emitted is a function of NarHash and NarSize,
            # both signed and both immutable for a given store path.
            #
            # It stays off for a different and smaller reason: `priority = 30` puts
            # the adapter ahead of cache.nixos.org for EVERY path, so enabling it
            # re-routes all substitution on this machine through a local daemon.
            # That is the intended design and it fails safe — the daemon 404s on any
            # internal error, upstream stays configured behind it, and
            # `.#p2p-substituter-protocol` asserts a build still succeeds with the
            # unit stopped — but it is the operator's call to make, not a default to
            # inherit.
            #
            # To turn it on:
            #   custom.p2pCache.enable = true;
            # then check it took:
            #   oligarchy-p2pd --config /etc/oligarchy/p2p/config.json check
            #   curl -s http://127.0.0.1:5111/nix-cache-info
            oligarchy-p2p.nixosModules.default

          ];
        };

        # Framework 13 AMD 7040 — iGPU only, no expansion-bay dGPU. Unverified
        # against real hardware (see hosts/framework13/hardware-configuration.nix).
        nixos-fw13 = {
          name = "Framework 13 (AMD 7040)";
          description = "Framework Laptop 13, AMD Ryzen 7040, integrated GPU only. Not yet verified on real hardware.";
          board = [
            nixos-hardware.nixosModules.framework-13-7040-amd
          ];
          hardware = ./hosts/framework13/hardware-configuration.nix;
          hostName = "nixos-fw13";
          modules = [
            {
              custom.platform = {
                # mkDefault so `oligarchy-ctl gpu-*` can write state.nix without
                # a conflicting-definition error — see the nixos host above.
                gpu = nixpkgs.lib.mkDefault "amd";
                cpu = "amd";
                framework = true;
                frameworkModel = "13";
                hasDgpu = false;
                displayGpu = "igpu"; # no dGPU on this chassis — see hasDgpu assertion in modules/platform.nix
              };
            }
          ];
        };

        # Pure Intel laptop (iGPU only, CPU inference).
        nixos-intel = {
          name = "Intel laptop";
          description = "Any Intel laptop with integrated graphics only. AI inference runs on the CPU.";
          board = [
            nixos-hardware.nixosModules.common-cpu-intel
            nixos-hardware.nixosModules.common-gpu-intel
            nixos-hardware.nixosModules.common-pc-laptop-ssd
          ];
          hardware = ./hosts/intel/hardware-configuration.nix;
          hostName = "nixos-intel";
          modules = [
            {
              # mkDefault on gpu — see the nixos host above (control-center
              # gpu-* actions write custom.platform.gpu at normal priority).
              custom.platform = { gpu = nixpkgs.lib.mkDefault "intel"; cpu = "intel"; framework = false; };
            }
          ];
        };

        # Intel + Nvidia Optimus laptop (PRIME render offload, CUDA AI stack).
        # Fill in the PCI bus ids in hosts/optimus/hardware-configuration.nix or here.
        nixos-optimus = {
          name = "Intel + Nvidia (Optimus)";
          description = "Intel laptop with an Nvidia GPU under PRIME offload, CUDA for AI. The PCI bus ids default to the common 0:2:0 / 1:0:0; check yours with lspci after install.";
          board = [
            nixos-hardware.nixosModules.common-cpu-intel
            nixos-hardware.nixosModules.common-gpu-intel # iGPU (primary display under offload)
            nixos-hardware.nixosModules.common-gpu-nvidia # = prime.nix (offload)
            nixos-hardware.nixosModules.common-pc-laptop-ssd
          ];
          hardware = ./hosts/optimus/hardware-configuration.nix;
          hostName = "nixos-optimus";
          modules = [
            {
              custom.platform = {
                # mkDefault on gpu — see the nixos host above.
                gpu = nixpkgs.lib.mkDefault "nvidia-optimus";
                cpu = "intel";
                framework = false;
                # Obtain with: lspci | grep -E 'VGA|3D|Display'  ("01:00.0" -> "PCI:1:0:0")
                nvidia.intelBusId = "PCI:0:2:0";
                nvidia.nvidiaBusId = "PCI:1:0:0";
              };
            }
          ];
        };

        # Any x86_64 desktop or non-Framework laptop. No nixos-hardware board
        # module: nothing here assumes a chassis. gpu = "auto" is modesetting
        # only, and the Framework 16's dGPU PCI id and ROCm gfx override are
        # cleared so nothing downstream points at hardware that isn't there.
        # Hardware settings detected at install time come from
        # hosts/installed/platform.json; without it this is the neutral
        # baseline. This is the installer's default target.
        nixos-generic = {
          name = "Generic x86_64 (auto-detected)";
          description = "Any x86_64 desktop or non-Framework laptop; hardware settings come from hosts/installed/platform.json.";
          board = [ ];
          hardware = ./hosts/generic/hardware-configuration.nix;
          hostName = "nixos-generic";
          modules = [
            {
              custom.platform = {
                # mkDefault on gpu — see the nixos host above.
                gpu = nixpkgs.lib.mkDefault "auto";
                framework = nixpkgs.lib.mkDefault false;
                frameworkModel = nixpkgs.lib.mkDefault null;
                hasDgpu = nixpkgs.lib.mkDefault false;
                dgpuPciId = nixpkgs.lib.mkDefault null;
                rocmGfxOverride = nixpkgs.lib.mkDefault null;
                bootIntroResolution = nixpkgs.lib.mkDefault "1920x1080";
                disablePcieAspm = nixpkgs.lib.mkDefault false;
                threadIrqs = nixpkgs.lib.mkDefault false;
                fingerprint = nixpkgs.lib.mkDefault false;
                lidSwitchAction = nixpkgs.lib.mkDefault "suspend";
              };
              custom.swap.fileSizeMiB = nixpkgs.lib.mkDefault null;
            }
          ];
        };

        nixos-asahi = {
          system = "aarch64-linux";
          name = "Apple Silicon Mac (Asahi Linux / aarch64)";
          description = "Apple Silicon Mac (M1 / M2 / M3) via tpwrules/nixos-apple-silicon. Requires the macOS Asahi stub (m1n1 + U-Boot) installed first.";
          board = [
            nixos-apple-silicon.nixosModules.apple-silicon-support
          ];
          hardware = ./hosts/asahi/hardware-configuration.nix;
          hostName = "nixos-asahi";
          modules = [
            {
              boot.loader.efi.canTouchEfiVariables = nixpkgs.lib.mkForce false;
              hardware.asahi = {
                enable = true;
                extractPeripheralFirmware = nixpkgs.lib.mkDefault true;
                peripheralFirmwareDirectory = nixpkgs.lib.mkDefault null;
                setupAsahiSound = nixpkgs.lib.mkDefault true;
                # Apple Video Decoder firmware (avd-fw) landed in nixpkgs after 25.11;
                # flip to true once nixpkgs is bumped past 25.11.
                avd.enable = nixpkgs.lib.mkDefault false;
              };
              custom.kernel.variant = "asahi";
              custom.platform = {
                gpu = nixpkgs.lib.mkDefault "apple";
                cpu = "apple";
                framework = false;
                frameworkModel = null;
                hasDgpu = false;
                dgpuPciId = null;
                rocmGfxOverride = null;
                bootIntroResolution = "1920x1080";
                disablePcieAspm = false;
                threadIrqs = false;
                fingerprint = false;
                lidSwitchAction = nixpkgs.lib.mkDefault "suspend";
              };
              custom.swap.fileSizeMiB = nixpkgs.lib.mkDefault null;
            }
          ];
        };
      };

      mkTarget = t: mkHostFor (t.system or system) (t.board ++ [ t.hardware { networking.hostName = t.hostName; } ] ++ t.modules);

      # A machine the ISO's installer put on a disk. `dir` holds what it wrote:
      # install.json (the target and the user's answers) and
      # hardware-configuration.nix (the scan), plus local.nix if the owner
      # made one (or oligarchy-new-host created). The target's own hardware file and host
      # name are the two things replaced; every other module is the target's,
      # in the same order. See installer/installed.nix and docs/installer.md.
      mkInstalled = dir:
        let
          lib = nixpkgs.lib;
          install = builtins.fromJSON (builtins.readFile (dir + "/install.json"));
          profile = install.profile or (throw "${toString dir}/install.json names no target");
          target = installTargets.${profile} or (throw
            "install.json asks for target '${profile}'; this tree has: ${lib.concatStringsSep ", " (builtins.attrNames installTargets)}");
          platformPath = dir + "/platform.json";
          hasPlatform = builtins.pathExists platformPath;
          platform = if hasPlatform then builtins.fromJSON (builtins.readFile platformPath) else null;
        in
        mkHostFor (target.system or system) (target.board
          ++ [ (dir + "/hardware-configuration.nix") (import ./installer/installed.nix { inherit install; }) ]
          ++ target.modules
          ++ lib.optional hasPlatform (import ./installer/platform.nix { inherit platform profile; })
          ++ [ ./installer/onboarding-module.nix ]
          ++ lib.optional (builtins.pathExists (dir + "/local.nix")) (dir + "/local.nix"));

      # What the installer's target page offers, in this order, and the CLI
      # that runs the same job from a TTY (the only installer path that needs
      # no desktop). installer/ is vendored from ArchibaldOS; see its README.
      installerProfiles = map
        (id: { inherit id; inherit (installTargets.${id}) name description; })
        [ "nixos" "nixos-fw13" "nixos-intel" "nixos-optimus" "nixos-generic" ];
      # The installer's prepare hook (vendored distroinstall, `prepareHook`):
      # after hosts/installed/{hardware-configuration.nix,install.json} are
      # written and before nixos-install, it records the machine's hardware
      # in hosts/installed/platform.json, which installer/platform.nix maps
      # onto custom.platform.* for the nixos-generic target. An absolute
      # store path, so it does not depend on PATH. Both installers get it.
      installerPrepareHook = [
        "${oligarchyHwDetect}/bin/oligarchy-hw-detect"
        "--write-platform"
        "{installedDir}/platform.json"
      ];
      oligarchyInstall = pkgs.callPackage ./installer/cli.nix {
        distro = "Oligarchy";
        source = self;
        profiles = installerProfiles;
        defaultProfile = "nixos-generic";
        prepareHook = installerPrepareHook;
      };

      # The live ISO's modules, named so tests/platform/contract.nix can
      # evaluate the same system (plus nixos-generators' install-iso format
      # module) and check that it is hardware-neutral.
      isoModules = commonModules ++ [
        # Hardware-neutral live image (PR 5 of the portability series). It
        # used to import nixos-hardware's framework-16-7040-amd and the
        # Framework 16 hardware file with framework = true, so the live
        # session carried Framework tweaks onto every machine it booted on.
        # Now: no board module, the generic hardware stub (ahci for SATA
        # disks, both KVM modules, redistributable firmware for either CPU
        # vendor), and the same neutral custom.platform baseline as
        # installTargets.nixos-generic. cpu has no "auto" value, so it
        # keeps its "amd" default; the only thing that selects is
        # amd_pstate=active, which an Intel kernel ignores. The installed
        # system gets its real hardware from the installer's scan and,
        # for nixos-generic, hosts/installed/platform.json.
        ./hosts/generic/hardware-configuration.nix
        {
          custom.platform = {
            gpu = "auto";
            framework = false;
            frameworkModel = null;
            hasDgpu = false;
            dgpuPciId = null;
            rocmGfxOverride = null;
            bootIntroResolution = "1920x1080";
            disablePcieAspm = false;
            threadIrqs = false;
            fingerprint = false;
          };
          # Early microcode for both CPU vendors. The Framework 16 hardware
          # file the ISO used before loaded AMD microcode only, and
          # hosts/generic leaves the choice to nixos-generate-config, so
          # without this the live image would ship no microcode at all.
          hardware.cpu.amd.updateMicrocode = true;
          hardware.cpu.intel.updateMicrocode = true;
        }

        "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-graphical-calamares-plasma6.nix"

        # The graphical installer installs Oligarchy: a target page (the
        # four laptops, plus plain NixOS) and a job that copies this flake
        # to /etc/nixos and installs `#installed` from it, instead of the
        # stock job's generic configuration.nix. docs/installer.md.
        (import ./installer/iso.nix {
          distro = "Oligarchy";
          source = self;
          profiles = installerProfiles;
          defaultProfile = "nixos-generic";
          prepareHook = installerPrepareHook;
        })

        ({ lib, pkgs, ... }: {
          # ISO-specific overrides
          networking.hostName = "oligarchy-iso";
          image.baseName = lib.mkForce "oligarchy";
          isoImage.volumeID = lib.mkForce "OLIGARCHY_X86_64";
          services.displayManager.sddm.enable = lib.mkForce true;
          services.displayManager.sddm.wayland.enable = lib.mkForce true;
          services.desktopManager.plasma6.enable = lib.mkForce true;
          # greetd is the production greeter but fights SDDM for tty1 on
          # the installer; force it off wherever SDDM was forced on.
          services.greetd.enable = lib.mkForce false;

          # The installer has no maintainer's home directory and is always
          # built purely, so configuration.nix's pure-eval advisory is
          # noise here — and it DOES reach this output: the ISO embeds the
          # system closure, so it evaluates system.build.toplevel, which is
          # where showWarnings sits. Silence it the way the advisory's own
          # text tells you to.
          custom.localOverrides.expected = lib.mkForce false;

          # Disable production services in ISO
          services.ollamaAgentic.enable = lib.mkForce false;
          custom.dcfCommunityNode.enable = lib.mkForce false;
          custom.dcfIdentity.enable = lib.mkForce false;
          services.dcf-tray.enable = lib.mkForce false;
          networking.firewall.strictEgress.enable = lib.mkForce false;
          networking.firewall.blocklists.enable = lib.mkForce false;
          hardware.cpuSecurity.enable = lib.mkForce false;
          custom.security.hardening.enable = lib.mkForce false;
          custom.malwareShield.enable = lib.mkForce false;
          custom.secrets.enable = lib.mkForce false;
          custom.mcpServers.enable = lib.mkForce false;
          custom.oligarchyForge.enable = lib.mkForce false;
          # HydraMesh is a requirement of the INSTALLED system, but its SBCL
          # (hydramesh-lisp) and Faust/GCC (hydramodem) builds have no place in
          # the installer image. Drop this mkForce if the ISO must ship them.
          custom.hydramesh.enable = lib.mkForce false;
          # configuration.nix (via commonModules) turns custom.nnnvim.enable
          # on for installed hosts. The installer must not inherit that:
          # Rule 9, ISO stays light. vim remains in systemPackages.
          custom.nnnvim.enable = lib.mkForce false;
          custom.nnnvim.withLsp = lib.mkForce false;
          # Rule 9 says the ISO stays light *by default*, not merely when a
          # module's `enable` default happens to be false. Personal apps
          # (android-mirror udev rules, adbusers, scrcpy) ride a
          # `custom.desktopFeatures` default — force the whole feature off.
          custom.desktopFeatures.enablePersonalApps = lib.mkForce false;
          custom.androidMirror.enable = lib.mkForce false;
          # Same Rule 9 reading: off by default already, forced anyway so
          # the installer never carries a tunnel or a secret slot for one.
          custom.vpn.enable = lib.mkForce false;
          custom.windscribeApp.enable = lib.mkForce false;

          # Rule 9: keep non-installer workstation services out of the live ISO.
          virtualisation.docker.rootless.enable = lib.mkForce false;
          programs.obs-studio.enable = lib.mkForce false;
          programs.wireshark.enable = lib.mkForce false;
          services.printing.enable = lib.mkForce false;

          # fwupd is enabled above for oligarchy-hw-detect, but the weekly
          # refresh timer phones LVFS the moment the live image nets up.
          systemd.timers.fwupd-refresh.wantedBy = lib.mkForce [ ];

          boot.supportedFilesystems = lib.mkForce [
            "btrfs"
            "reiserfs"
            "vfat"
            "f2fs"
            "xfs"
            "ntfs"
            "cifs"
          ];

          users.users.nixos = {
            isNormalUser = true;
            extraGroups = [ "wheel" "networkmanager" "video" "audio" ];
            initialHashedPassword = lib.mkForce null;
            initialPassword = "nixos";
          };

          users.motd = ''
            Oligarchy Live Installer (x86_64)
              Graphical installer : Calamares auto-launches in Plasma (or Desktop icon)
              CLI / TTY installer : sudo oligarchy-install --profile nixos-generic --user <name> --hostname <host>
              Hardware detection  : sudo oligarchy-hw-detect
              Wi-Fi setup         : nmtui  (or: nmcli device wifi connect <SSID> password <pass>)
              Live login          : nixos / nixos (passwordless sudo)
          '';
          services.getty.helpLine = lib.mkForce ''
            Oligarchy Live Installer (x86_64) — login: nixos / nixos (passwordless sudo)
            Run `sudo oligarchy-install --help` for the TTY installer or `nmtui` for Wi-Fi.
          '';

          # installation-cd-graphical-calamares-plasma6.nix links nixos-manual.desktop
          # even when documentation.nixos.enable = false; drop the dangling symlink.
          system.activationScripts.installerDesktopCleanup = lib.stringAfter [ "installerDesktop" ] ''
            if [ -L /home/nixos/Desktop/nixos-manual.desktop ] && [ ! -e /home/nixos/Desktop/nixos-manual.desktop ]; then
              rm -f /home/nixos/Desktop/nixos-manual.desktop
            fi
          '';

          services.getty.autologinUser = "nixos";
          services.displayManager.autoLogin = {
            enable = true;
            user = "nixos";
          };

          # sshd runs at boot on every NixOS installer image. With the
          # published password above and PasswordAuthentication on, anyone
          # who could reach :22 logged in as a passwordless-sudo wheel
          # user. The firewall admits :22 on tailscale0 only, so that was
          # the tailnet, if the live session ever joined it; and NixOS's
          # default KbdInteractiveAuthentication = true is a second
          # password path through PAM, so both are off. Keys still work:
          # put one in ~nixos/.ssh/authorized_keys from the live session.
          services.openssh = {
            enable = true;
            settings = {
              PermitRootLogin = "prohibit-password";
              PasswordAuthentication = false;
              KbdInteractiveAuthentication = false;
            };
          };

          documentation.enable = false;
          documentation.nixos.enable = false;

          # Framework hardware-detect + fwupd firmware-check helper —
          # run `oligarchy-hw-detect` from a TTY before nixos-install.
          # oligarchy-adopt ships beside it so the locale round-trip is
          # available on the installed system without fetching anything:
          # the user runs it once, after install, before the first switch.
          # oligarchy-install is the installer from a TTY: the same job the
          # graphical installer runs (installer/), with flags for answers.
          environment.systemPackages = [ oligarchyHwDetect oligarchyAdopt oligarchyInstall pkgs.iw ];
          services.fwupd.enable = lib.mkForce true;
        })
      ];

      # Apple Silicon / Asahi ARM64 live installer ISO modules.
      # Built natively on aarch64-linux (e.g. GitHub Actions ubuntu-24.04-arm).
      asahiInstallerProfiles = map
        (id: { inherit id; inherit (installTargets.${id}) name description; })
        [ "nixos-asahi" ];

      asahiIsoModules = (commonModulesFor "aarch64-linux") ++ [
        nixos-apple-silicon.nixosModules.apple-silicon-support
        {
          boot.loader.efi.canTouchEfiVariables = nixpkgs.lib.mkForce false;
          hardware.asahi = {
            enable = true;
            extractPeripheralFirmware = true;
            peripheralFirmwareDirectory = null;
            setupAsahiSound = true;
            avd.enable = nixpkgs.lib.mkDefault false;
          };
          custom.kernel.variant = "asahi";
          custom.platform = {
            gpu = "apple";
            cpu = "apple";
            framework = false;
            frameworkModel = null;
            hasDgpu = false;
            dgpuPciId = null;
            rocmGfxOverride = null;
            bootIntroResolution = "1920x1080";
            disablePcieAspm = false;
            threadIrqs = false;
            fingerprint = false;
          };
        }

        "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-graphical-calamares-plasma6.nix"

        (import ./installer/iso.nix {
          distro = "Oligarchy";
          source = self;
          profiles = asahiInstallerProfiles;
          defaultProfile = "nixos-asahi";
        })

        ({ lib, pkgs, ... }:
          let
            asahiAdopt = pkgs.callPackage ./modules/locale/adopt.nix { };
            asahiInstall = pkgs.callPackage ./installer/cli.nix {
              distro = "Oligarchy";
              source = self;
              profiles = asahiInstallerProfiles;
              defaultProfile = "nixos-asahi";
            };
          in
          {
            networking.hostName = "oligarchy-asahi-iso";
            image.baseName = lib.mkForce "oligarchy-asahi";
            isoImage.volumeID = lib.mkForce "OLIGARCHY_ASAHI";
            nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

            # installation-cd-base.nix enables hardware.enableAllHardware, which
            # lists legacy x86 SATA/PATA drivers (e.g. sata_inic162x) that
            # linux-asahi does not build. Allow missing initrd modules so
            # makeModulesClosure keeps every Apple Silicon module without
            # aborting on absent x86 storage drivers.
            boot.initrd.allowMissingModules = true;
            services.displayManager.sddm.enable = lib.mkForce true;
            services.displayManager.sddm.wayland.enable = lib.mkForce true;
            services.desktopManager.plasma6.enable = lib.mkForce true;
            services.greetd.enable = lib.mkForce false;

            custom.localOverrides.expected = lib.mkForce false;

            # Disable production services in ISO (mirrors x86_64 isoModules)
            services.ollamaAgentic.enable = lib.mkForce false;
            custom.dcfCommunityNode.enable = lib.mkForce false;
            custom.dcfIdentity.enable = lib.mkForce false;
            services.dcf-tray.enable = lib.mkForce false;
            networking.firewall.strictEgress.enable = lib.mkForce false;
            networking.firewall.blocklists.enable = lib.mkForce false;
            hardware.cpuSecurity.enable = lib.mkForce false;
            custom.security.hardening.enable = lib.mkForce false;
            custom.malwareShield.enable = lib.mkForce false;
            custom.secrets.enable = lib.mkForce false;
            custom.mcpServers.enable = lib.mkForce false;
            custom.oligarchyForge.enable = lib.mkForce false;
            custom.hydramesh.enable = lib.mkForce false;
            custom.nnnvim.enable = lib.mkForce false;
            custom.nnnvim.withLsp = lib.mkForce false;
            custom.desktopFeatures.enablePersonalApps = lib.mkForce false;
            custom.androidMirror.enable = lib.mkForce false;
            custom.vpn.enable = lib.mkForce false;
            custom.windscribeApp.enable = lib.mkForce false;
            virtualisation.docker.rootless.enable = lib.mkForce false;
            programs.obs-studio.enable = lib.mkForce false;
            programs.wireshark.enable = lib.mkForce false;
            services.printing.enable = lib.mkForce false;
            systemd.timers.fwupd-refresh.wantedBy = lib.mkForce [ ];

            # Exclude ZFS so linux-asahi never trips on out-of-tree ZFS modules.
            boot.supportedFilesystems = lib.mkForce [
              "btrfs"
              "vfat"
              "f2fs"
              "xfs"
              "ntfs"
              "cifs"
            ];

            # Avoid warning on non-ideal mdadm config in live images
            boot.swraid.mdadmConf = ''
              PROGRAM ${pkgs.coreutils}/bin/true
            '';

            users.users.nixos = {
              isNormalUser = true;
              extraGroups = [ "wheel" "networkmanager" "video" "audio" ];
              initialHashedPassword = lib.mkForce null;
              initialPassword = "nixos";
            };

            users.motd = ''
              Oligarchy Live Installer (Apple Silicon / Asahi aarch64)
                Graphical installer : Calamares auto-launches in Plasma (or Desktop icon)
                CLI / TTY installer : sudo oligarchy-install --profile nixos-asahi --user <name> --hostname <host>
                Wi-Fi setup         : nmtui  (or: nmcli device wifi connect <SSID> password <pass>)
                Live login          : nixos / nixos (passwordless sudo)
            '';
            services.getty.helpLine = lib.mkForce ''
              Oligarchy Live Installer (Apple Silicon / Asahi aarch64) — login: nixos / nixos (passwordless sudo)
              Run `sudo oligarchy-install --help` for the TTY installer or `nmtui` for Wi-Fi.
            '';

            system.activationScripts.installerDesktopCleanup = lib.stringAfter [ "installerDesktop" ] ''
              if [ -L /home/nixos/Desktop/nixos-manual.desktop ] && [ ! -e /home/nixos/Desktop/nixos-manual.desktop ]; then
                rm -f /home/nixos/Desktop/nixos-manual.desktop
              fi
            '';

            services.getty.autologinUser = "nixos";
            services.displayManager.autoLogin = {
              enable = true;
              user = "nixos";
            };

            services.openssh = {
              enable = true;
              settings = {
                PermitRootLogin = "prohibit-password";
                PasswordAuthentication = false;
                KbdInteractiveAuthentication = false;
              };
            };

            documentation.enable = false;
            documentation.nixos.enable = false;

            environment.systemPackages = [ asahiAdopt asahiInstall pkgs.iw ];
          })
      ];

    in
    {
      # ════════════════════════════════════════════════════════════════════════
      # System Configurations (one per hardware target)
      # ════════════════════════════════════════════════════════════════════════

      # ════════════════════════════════════════════════════════════════════════
      # nixosModules.default — the shared Oligarchy module stack, for flakes
      # that are not this one.
      #
      # Exactly what mkHost puts under every host before the host's own
      # modules: commonModules (custom.platform, custom.user, custom.locale,
      # configuration.nix and the feature modules) plus the Home Manager
      # integration. No hardware-configuration.nix and no nixos-hardware board
      # module, so the consumer supplies its own disk/boot scan and picks its
      # hardware through custom.platform (framework defaults to true, the
      # Framework 16 baseline; set custom.platform.framework = false and
      # gpu = "auto" for generic x86_64 hardware, as nixos-generic does).
      #
      # The stack's modules read flake inputs from module arguments
      # (specialArgs: inputs, nixpkgs-unstable, hydramesh, ...). A consumer
      # does not pass those, so they are injected here through _module.args.
      # A consumer that does pass the same name in specialArgs gets a
      # "defined multiple times" error rather than a silent override.
      # ════════════════════════════════════════════════════════════════════════
      nixosModules.oligarchy = {
        imports = commonModules ++ [ hmModule ];
        _module.args = specialArgs;
      };
      nixosModules.default = self.nixosModules.oligarchy;

      # Framework 16 AMD 7040 — the original target, behaviour unchanged.
      nixosConfigurations.nixos = mkTarget installTargets.nixos;

      # This tree as the installer left it in /etc/nixos on an installed
      # machine: `sudo nixos-rebuild switch --flake /etc/nixos#installed`.
      # Absent from the repository itself (there is no hosts/installed here):
      # a null attribute name is omitted, and mkInstalled is never forced.
      nixosConfigurations.${if builtins.pathExists ./hosts/installed/install.json then "installed" else null} =
        mkInstalled ./hosts/installed;

      # ────────────────────────────────────────────────────────────────────
      # The maintainer's actual machine: `nixos` plus hosts/asher.
      #
      # Same hardware as `nixos` above — this adds no hardware-configuration
      # and no nixos-hardware profile, only one person's toggles. Those
      # toggles used to live at ~/.config/oligarchy/local.nix and reached the
      # build only under `--impure`; pure evaluation answers `pathExists`
      # FALSE rather than erroring, so a forgotten flag silently built a
      # different machine with no warning of any kind (hosts/asher/default.nix
      # carries the incident that motivated moving them in here).
      #
      # extendModules, NOT a second mkHost list. `nixos`'s module list above
      # is ~130 lines carrying the plugin runtime, the P2P substituter, the
      # DSP VM and their reasoning; a copy would drift from it silently. This
      # way `.#nixos` is literally not edited — `git diff` proves that in one
      # line — and the fresh-clone-minimal promise it makes is untouched.
      # Same idiom the session-survives-switch and locale-contract gates use
      # further down this file.
      #
      #   sudo nixos-rebuild switch --flake .#nixos-asher     (no --impure)
      # ────────────────────────────────────────────────────────────────────
      nixosConfigurations.nixos-asher =
        self.nixosConfigurations.nixos.extendModules { modules = [ ./hosts/asher ]; };

      # Framework 13 AMD 7040 — iGPU only, no expansion-bay dGPU. Unverified
      # against real hardware (see hosts/framework13/hardware-configuration.nix).
      nixosConfigurations.nixos-fw13 = mkTarget installTargets.nixos-fw13;

      # Pure Intel laptop (iGPU only, CPU inference).
      nixosConfigurations.nixos-intel = mkTarget installTargets.nixos-intel;

      # Intel + Nvidia Optimus laptop (PRIME render offload, CUDA AI stack).
      # Fill in the PCI bus ids in hosts/optimus/hardware-configuration.nix or here.
      nixosConfigurations.nixos-optimus = mkTarget installTargets.nixos-optimus;

      # Generic x86_64 desktop or non-Framework laptop — hardware-neutral.
      nixosConfigurations.nixos-generic = mkTarget installTargets.nixos-generic;

      # Apple Silicon Mac (M1 / M2 / M3 — aarch64-linux via nixos-apple-silicon).
      nixosConfigurations.nixos-asahi = mkTarget installTargets.nixos-asahi;

      # ════════════════════════════════════════════════════════════════════════
      # Headless CI build server (custom.ciBuilder).
      #
      # The machine that runs what nothing else runs. Sixteen `nix build
      # .#<gate>` outputs and five runNixOSTest suites exist in this tree and
      # no CI system referenced any of them; this host is where they run on a
      # schedule instead of when somebody remembers.
      #
      # Not a laptop, so no nixos-hardware profile and no dGPU story. The two
      # things that matter here are nested KVM (plugins-tier2-runtime boots a
      # guest inside a guest) and disk (malwareScan realizes the whole ~48.6
      # GiB closure). modules/ci-builder.nix carries both, and reads
      # custom.platform.cpu below to pick kvm_amd vs kvm_intel rather than
      # hardcoding a vendor.
      #
      # oligarchy-plugins.nixosModules.default is imported for its microvm.nix
      # host module: custom.ciBuilder.sandbox puts the agent-review runner —
      # the only lane that reads fork pull-request content, and the only one
      # holding API keys — inside a guest. custom.plugins.enable defaults to
      # false, so importing it costs nothing else.
      # ════════════════════════════════════════════════════════════════════════
      nixosConfigurations.builder = mkHost [
        ./hosts/builder/hardware-configuration.nix
        ./modules/ci-builder.nix
        oligarchy-plugins.nixosModules.default
        {
          networking.hostName = "nixos-builder";
          # Set `cpu` to this box's actual vendor: it selects the nested-virt
          # modprobe line in modules/ci-builder.nix. `gpu` is irrelevant on a
          # headless host but the option is an enum with no "none" member.
          custom.platform = {
            # mkDefault on gpu — see the nixos host above.
            gpu = nixpkgs.lib.mkDefault "amd";
            cpu = "amd";
            framework = false;
            hasDgpu = false;
            displayGpu = "igpu";
          };

          # Headless CI box: it has no ~/.config/oligarchy and never will, by
          # construction — every one of its builds is a pure evaluation on
          # purpose. Silence configuration.nix's pure-eval advisory here so it
          # stays a signal rather than a line every gates.yml run prints.
          # The three alternate laptops deliberately keep it: they are real
          # machines somebody could sit down at and forget --impure on.
          custom.localOverrides.expected = false;

          custom.ciBuilder = {
            enable = true;
            # Provision this out of band (sops-nix, or root-owned by hand).
            # Never a path literal — that copies the token into the store.
            tokenFile = "/var/lib/secrets/github-runner-token";
          };
        }
      ];

      # ════════════════════════════════════════════════════════════════════════
      # Installation ISO & Tests
      # ════════════════════════════════════════════════════════════════════════
      packages.${system} = {
        # Docs drift gate — TrvthNvke. Verifies every `truth:claim` in
        # AGENTS.md, docs/architecture.md and README.md against this source
        # tree: documented files exist, documented strings are still in the
        # files they are attributed to, required headings survive. No KVM, no
        # network, seconds. The eval lane runs it on every push; locally:
        #   nix build .#trvthnvke-docs
        # `command` claims are disabled by policy (command_mode = "off"), so
        # nothing in the docs can execute anything here — it is a pure read of
        # the tree.
        #
        # Reads `$src` in place rather than copying it first: the tracked tree
        # is ~38 MB (assets/ is most of it) and `verify` opens files read-only
        # — only `--receipt` would write, and we do not pass it. The upstream
        # README's copy-then-verify recipe is for trees that need to be
        # writable; this one does not.
        trvthnvke-docs = pkgs.runCommand "trvthnvke-docs"
          {
            nativeBuildInputs = [ trvthnvke.packages.${system}.trvthnvke ];
            src = self;
          } ''
          trvthnvke --root "$src" verify --fail
          touch "$out"
        '';

        # ISO installer
        # Pass `system`, NOT `pkgs`: handing nixosGenerate an externally-built
        # pkgs sets nixpkgs.pkgs, which collides with the `{ nixpkgs.config = … }`
        # module in commonModules and trips the "externally created instance"
        # assertion (nixpkgs lib/eval-config.nix only sets nixpkgs.pkgs when
        # pkgs != null). With `system`, nixpkgs is built internally and honours
        # nixpkgs.config.
        # The DSP coprocessor guest, as a UEFI-bootable image: exactly the one
        # .#nixos boots (mkDspImage, built from that host's custom.vm.dsp).
        #
        # This exists so the guest stops being a hand-copied artifact built out
        # of tree. Three files in this repo used to look like they defined that
        # VM and none of them did; when the image stopped booting there was
        # nothing to rebuild it from.
        dsp-vm-qcow = self.nixosConfigurations.nixos.config.custom.vm.dsp.archibaldOS.diskImage;

        # velocitty — the X11 terminal behind custom.terminal.system. Built
        # here rather than in the module so `nix build .#velocitty` is a gate
        # in its own right: it proves the zig 0.16 toolchain resolves, that
        # build.zig's hardcoded /usr/{include,lib} were successfully redirected
        # at the X11 tree, and that the install layout upstream declares
        # (bin + .desktop + icon + man page) actually lands.
        #
        # zig comes from the `nixpkgs-zig` input and nowhere else — velocitty
        # needs 0.16.0 and both of our other nixpkgs cap at 0.15.2. It is a
        # nativeBuildInput, so it never reaches a system closure.
        velocitty = pkgs.callPackage ./modules/terminal/velocitty.nix {
          inherit (inputs.nixpkgs-zig.legacyPackages.${system}) zig_0_16;
          src = inputs.velocitty;
        };

        # ════════════════════════════════════════════════════════════════════
        # velocitty-tests -- the runtime gate for the system terminal.
        #
        # This exists because velocitty's worst failure mode is INVISIBLE to
        # every structural check, and CLAUDE.md's windscribe rule says a gate
        # must exercise what the subsystem DOES.
        #
        # Font discovery is `fc-match` plus a fallback list of hardcoded Arch
        # paths under /usr/share/fonts that do not exist on NixOS. When both
        # legs miss, velocitty opens its window, spawns its -e child, renders
        # NOTHING, and exits 0.
        #
        # And there is no log line to catch it by: the "no fonts found;
        # drawing without glyphs" message goes through `Debug.log`, which is
        # `if (builtin.mode == .Debug)` in src/debug.zig -- compiled out of the
        # ReleaseFast build we ship. Grepping stderr for it, the obvious gate,
        # is therefore VACUOUS: it can never fire in a release build. Measured,
        # not assumed: a font-starved release velocitty prints nothing at all.
        #
        # So the only observable is the rendered pixels, and that is what
        # check 4 measures -- with check 5 deliberately breaking the
        # guarantee and asserting the measurement notices, the discipline
        # .#p2p-selftest uses. The numbers behind the thresholds, on a
        # 640x400 root: an empty root has 1 distinct pixel value, a
        # font-starved velocitty 4, and a working one 166.
        #
        # There is also no --help and no --version, so no cheap smoke test
        # exists: the gate has to start a real X server and a real PTY child.
        #
        # UNMEASURED here, deliberately named rather than implied: keyboard
        # and XInput2 input (nothing sends a key); the `hyprctl monitors -j`
        # scale query, which has no hyprctl here and falls back to 60 Hz; the
        # TOML config at ~/.config/velocitty/config.toml; the kitty graphics
        # protocol; glyph SHAPES (check 4 proves non-blank, not correct);
        # XWayland, since this is a bare X server and not a Hyprland session;
        # and the real-session font path, because here fc-match reads a
        # generated fonts.conf rather than NixOS's /etc/fonts. Upstream's
        # golden-PNG tests under tests/ are not reachable -- build.zig declares
        # no `test` step, and upstream's own font tests open the same dead Arch
        # paths with `catch return` -- so pixel-EXACT rasterisation is the
        # named follow-up, not something this gate covers.
        #
        # Run on demand:  nix build .#velocitty-tests
        # ════════════════════════════════════════════════════════════════════
        velocitty-tests =
          let
            velocitty = self.packages.${system}.velocitty;
            fontsConf = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
            # Adversary build for check 6: the SAME patched source, with the
            # font-path pins from velocitty.nix's postPatch deliberately NOT
            # applied. If patches/0002 does its job the five font tests skip
            # and PRINT why -- and that printed line is exactly what
            # velocitty.nix's checkPhase greps for in order to refuse a silent
            # skip. Building it here is what proves that grep has something to
            # find: a check nothing can trip is not a check.
            unpinnedSuite = pkgs.runCommand "velocitty-unpinned-suite"
              {
                nativeBuildInputs = [
                  inputs.nixpkgs-zig.legacyPackages.${system}.zig_0_16
                  pkgs.gnupatch
                  pkgs.coreutils
                ];
              } ''
              mkdir -p src-tree $out
              cp -r --no-preserve=mode,ownership ${inputs.velocitty}/. src-tree/
              cd src-tree
              patch -p1 < ${./modules/terminal/patches/0001-build-add-a-test-step-so-zig-build-test-runs-the-tes.patch}
              patch -p1 < ${./modules/terminal/patches/0002-src-font-tests-must-skip-loudly-not-pass-silently.patch}
              export ZIG_GLOBAL_CACHE_DIR=$(mktemp -d) HOME=$TMPDIR
              # Expected to SUCCEED with skips -- that is the point.
              TERM=dumb zig build test --summary all -Dcpu=baseline > $out/log 2>&1 || true
              cat $out/log
            '';

            # No font directories at all, so fc-match resolves nothing and
            # velocitty falls all the way through to its dead FHS list.
            starvedConf = pkgs.writeText "velocitty-starved-fonts.conf" ''
              <?xml version="1.0"?>
              <!DOCTYPE fontconfig SYSTEM "fonts.dtd">
              <fontconfig><cachedir>/tmp/velocitty-gate-fc</cachedir></fontconfig>
            '';
          in
          pkgs.runCommand "velocitty-tests"
            {
              nativeBuildInputs = [
                velocitty
                pkgs.xorg.xorgserver
                pkgs.xorg.xwd
                pkgs.fontconfig
                pkgs.coreutils
                pkgs.gnugrep
              ];
              meta = with nixpkgs.lib; {
                description = "Assert velocitty starts, -e runs a real PTY child, and it actually draws glyphs";
                license = licenses.mit;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out work/home work/cfg /tmp/velocitty-gate-fc
              cd work
              export HOME=$PWD/home
              export XDG_CONFIG_HOME=$PWD/cfg

              fail=0
              checks=0
              ok()  { echo "  ok   $1"; }
              bad() { echo "  FAIL $1" >&2; fail=1; }

              # Start an X server, run velocitty against it with the given
              # fontconfig, and report how many DISTINCT pixel values the root
              # window ends up holding. Blank window -> a handful; real glyphs
              # -> antialiasing puts it in the hundreds.
              draw_and_count() { # $1 label  $2 FONTCONFIG_FILE  $3 display
                Xvfb "$3" -screen 0 640x400x24 >/dev/null 2>&1 &
                xpid=$!
                for _ in $(seq 1 50); do
                  DISPLAY=$3 xwd -root >/dev/null 2>&1 && break
                  sleep 0.2
                done
                # The marker path is built HERE and handed to `sh -c` as $0:
                # interpolating it into the single-quoted inner script would
                # leave $1 to be expanded by that inner shell, not this one.
                marker="$PWD/$1-child-ran"
                FONTCONFIG_FILE=$2 DISPLAY=$3 \
                  velocitty --class gate --title gate \
                    -e sh -c 'printf "ABCDEFGHIJ abcdefghij 0123456789\n"; touch "$0"; sleep 6' \
                    "$marker" \
                    > "$1.out" 2>&1 &
                vpid=$!
                sleep 4
                DISPLAY=$3 xwd -root > "$1.xwd" 2>/dev/null
                kill $vpid 2>/dev/null || true; wait $vpid 2>/dev/null || true
                kill $xpid 2>/dev/null || true; wait $xpid 2>/dev/null || true
                # Skip the xwd header + colormap, then count unique 4-byte pixels.
                tail -c +3200 "$1.xwd" | od -An -tx4 -w4 -v | sort -u | wc -l
              }

              # ── 1. the loader ─────────────────────────────────────────────
              # With no DISPLAY velocitty must fail to CONNECT, not fail to
              # LOAD. Dynamic linking completes before the X connect, so "it
              # got far enough to complain about X" proves libX11, libXi and
              # the STUB-linked libxkbcommon all resolved -- and that rpath is
              # the only thing resolving libxkbcommon, since the stub velocitty
              # links against is never installed.
              checks=$((checks + 1))
              set +e
              env -u DISPLAY -u WAYLAND_DISPLAY timeout 20 velocitty -e true >loader.out 2>&1
              rc=$?
              set -e
              echo "--- no-DISPLAY run (exit $rc) ---"; cat loader.out || true
              if [ "$rc" -eq 124 ]; then
                bad "velocitty hung with no DISPLAY instead of failing"
              elif grep -qi "cannot open shared object\|error while loading shared libraries" loader.out; then
                bad "velocitty died in the dynamic loader -- the rpath is broken"
              else
                ok "dynamic linking resolves (failed at the X connect, not at load)"
              fi

              # ── 2. the harness itself ────────────────────────────────────
              # Checked before check 4 so a broken harness cannot masquerade
              # as a broken terminal.
              checks=$((checks + 1))
              got=$(FONTCONFIG_FILE=${fontsConf} fc-match -f '%{file}' monospace)
              case "$got" in
                ${pkgs.dejavu_fonts}*) ok "fc-match resolves monospace to the font this gate provides" ;;
                *) bad "harness broken: fc-match gave '$got', not a dejavu path" ;;
              esac

              # ── 3. THE assertion: -e really spawns and runs the child ─────
              # The exact path every rewired call site depends on -- window
              # created, PTY allocated, command after -e exec'd. The pass
              # condition is the SIDE-EFFECT FILE, not the exit status:
              # main.zig runs a DebugAllocator that reports leaks at shutdown,
              # so a non-zero exit can mean something unrelated to what is
              # being measured.
              checks=$((checks + 1))
              good=$(draw_and_count good ${fontsConf} :91)
              echo "--- good run output ---"; cat good.out || true
              if [ -f good-child-ran ]; then
                ok "-e spawned a real PTY child and the child ran"
              else
                bad "-e did not run the command: no side effect from the child"
              fi

              # ── 4. it is actually drawing glyphs ─────────────────────────
              # Closes the silent failure: checks 1-3 are ALL satisfied by a
              # terminal rendering an empty rectangle.
              checks=$((checks + 1))
              if [ "$good" -ge 32 ]; then
                ok "velocitty drew glyphs ($good distinct pixel values)"
              else
                bad "velocitty drew a blank window ($good distinct pixel values, want >= 32)"
              fi

              # ── 5. and the measurement has teeth ─────────────────────────
              # Break the guarantee on purpose and assert check 4 notices. A
              # check that cannot fail is not a check; this is what stops
              # check 4 quietly becoming scenery.
              checks=$((checks + 1))
              starved=$(draw_and_count starved ${starvedConf} :92)
              if [ "$starved" -le 8 ]; then
                ok "a font-starved velocitty measures blank ($starved values) -- check 4 can fail"
              else
                bad "font starvation still measured $starved distinct values: check 4 is vacuous"
              fi

              # ── 6. the unit suite's skip is visible, not silent ──────────
              # velocitty.nix's checkPhase refuses a test run that SKIPPED,
              # because a skipped font test is the vacuity patches/0002 exists
              # to kill. This asserts that refusal has teeth: the same source,
              # built WITHOUT the font pins, must both skip and say so.
              checks=$((checks + 1))
              if grep -q "SKIP: font not installed" ${unpinnedSuite}/log \
                && grep -qE "[0-9]+ skip" ${unpinnedSuite}/log; then
                n=$(grep -c "SKIP: font not installed" ${unpinnedSuite}/log)
                ok "without the font pins the suite skips loudly ($n printed), so checkPhase can refuse it"
              else
                sed -n "1,40p" ${unpinnedSuite}/log >&2
                bad "an unpinned build reported no skip -- velocitty.nix's skip check is vacuous"
              fi

              # ── anti-vacuity ─────────────────────────────────────────────
              if [ "$checks" -lt 6 ]; then
                echo "  FAIL only $checks checks ran; expected 6" >&2; fail=1
              else
                echo "  ok   $checks checks ran"
              fi

              [ "$fail" -eq 0 ] || { echo "velocitty-tests: FAILED" >&2; exit 1; }
              echo "velocitty-tests: starts, -e runs its child, and draws real glyphs ($good vs $starved)" \
                | tee $out/result
            '';

        # ════════════════════════════════════════════════════════════════════
        # terminal-contract — custom.terminal's eval-time half.
        #
        # The stated contract is two-sided and only one side is obvious:
        # velocitty becomes the SYSTEM terminal, and kitty STAYS the
        # interactive default. The second half is the one that rots silently,
        # because nothing breaks visibly if someone "tidies up" by pointing
        # $terminal or TERMINAL at velocitty too -- so it is asserted here in
        # both the on and the off state.
        #
        # Also asserted: that the rewired call sites actually reference the
        # wrapper, so this gate is about THIS change and not merely about
        # option plumbing; and that the interactive kitty declarations are
        # still present, which is the tripwire for a blanket sed.
        #
        # Eval-only, but NOT input-free: computing the on-state wrapper's
        # store path evaluates the velocitty derivation, which forces the
        # `velocitty` and `nixpkgs-zig` inputs to be FETCHED (not built).
        #
        # Run on demand:  nix build .#terminal-contract
        # ════════════════════════════════════════════════════════════════════
        terminal-contract =
          let
            lib' = nixpkgs.lib;
            base = self.nixosConfigurations.nixos;
            with' = ms: (base.extendModules { modules = ms; }).config;

            off = base.config;
            on = with' [{ custom.terminal.velocitty.enable = true; }];
            # configuration.nix turns the XDG layer ON, so the "disabled"
            # comparison has to be constructed rather than taken from base.
            xdgOff = with' [{ custom.terminal.xdg.enable = nixpkgs.lib.mkForce false; }];
            xdgList = off.environment.etc."xdg/xdg-terminals.list".text;
            asher = self.nixosConfigurations.nixos-asher.config;

            hmOf = c: c.home-manager.users.asher;
            desktopOf = c:
              (hmOf c).home.file.".local/share/applications/oligarchy-update.desktop".text;
            icewmOf = c: c.environment.etc."icewm/menu".text;
            hasPkg = c: n: lib'.any (p: lib'.hasPrefix n (p.name or "")) c.environment.systemPackages;

            ctlSrc = builtins.readFile ./home/apps/control-center/oligarchy-ctl.sh;
            hyprSrc = builtins.readFile ./home/hyprland/default.nix;
            waybarSrc = builtins.readFile ./home/waybar/default.nix;

            payload = builtins.toJSON {
              # ── anti-vacuity, first: the toggle must actually DO something.
              # If a refactor makes velocitty.enable inert, every check below
              # still passes green, so this is the one that has to fail.
              wrapperMovesWithToggle =
                off.custom.terminal.system.command.outPath
                  != on.custom.terminal.system.command.outPath;

              # ── (a) the off state is today, unchanged. The ISO claim.
              offSystemIsUserTerminal =
                off.custom.terminal.system.package.outPath
                  == off.custom.terminal.user.package.outPath;
              offSystemIsKitty = lib'.hasPrefix "kitty" off.custom.terminal.system.package.name;
              offInstallsNoVelocitty = !(hasPkg off "velocitty");
              offHasWrapper = hasPkg off "oligarchy-system-term";

              # ── (b) the on state moves the SYSTEM terminal only.
              onSystemIsVelocitty = lib'.hasPrefix "velocitty" on.custom.terminal.system.package.name;
              onInstallsVelocitty = hasPkg on "velocitty";
              # The user's literal requirement, in both states.
              onUserStillKitty = lib'.hasPrefix "kitty" on.custom.terminal.user.package.name;
              offUserStillKitty = lib'.hasPrefix "kitty" off.custom.terminal.user.package.name;
              onTerminalEnvStillKitty = (hmOf on).home.sessionVariables.TERMINAL == "kitty";
              offTerminalEnvStillKitty = (hmOf off).home.sessionVariables.TERMINAL == "kitty";

              # ── (c) the host opt-in landed.
              asherSystemIsVelocitty = lib'.hasPrefix "velocitty" asher.custom.terminal.system.package.name;
              asherUserStillKitty = lib'.hasPrefix "kitty" asher.custom.terminal.user.package.name;

              # ── (d) the rewires are real, in the RENDERED config.
              updateDesktopUsesWrapper = lib'.hasInfix "oligarchy-system-term" (desktopOf on);
              updateDesktopDropsKitty = !(lib'.hasInfix "/bin/kitty" (desktopOf on));
              icewmRebuildUsesWrapper = lib'.hasInfix "oligarchy-system-term" (icewmOf on);
              # The stale entry this replaced: `nixos-rebuild switch` with no
              # --flake, which read an /etc/nixos this distro never maintained.
              icewmDropsFlaglessRebuild = !(lib'.hasInfix "kitty -e sudo nixos-rebuild" (icewmOf on));
              ctlHasSystemTerminal = lib'.hasInfix "visible_system" ctlSrc;
              ctlRoutesSecuritySweeps = lib'.hasInfix "visible_system oligarchy-security status" ctlSrc;
              hyprUpdateBindHasTerminal = lib'.hasInfix
                "$mod SHIFT, U, exec, /run/current-system/sw/bin/oligarchy-system-term"
                hyprSrc;
              waybarUpdateUsesWrapper = lib'.hasInfix
                "oligarchy-system-term --class oligarchy-update"
                waybarSrc;

              # ── (d2) the XDG layer. Anti-vacuity first: if the toggle is
              # inert, everything below it is free.
              xdgListMovesWithToggle =
                (off.environment.etc ? "xdg/xdg-terminals.list")
                  && !(xdgOff.environment.etc ? "xdg/xdg-terminals.list");
              xdgOffInstallsNothing = !(hasPkg xdgOff "xdg-terminal-exec");
              xdgPackageInstalled = hasPkg off "xdg-terminal-exec";
              xdgListNamesUserTerminal =
                lib'.head (lib'.splitString "\n" xdgList) == off.custom.terminal.user.desktopId;
              # A desktop-scoped list OUTRANKS the default one, so leaving it
              # unset would let a stray Hyprland list elsewhere win.
              xdgHyprlandListAgrees =
                off.environment.etc."xdg/hyprland-xdg-terminals.list".text == xdgList;
              xdgListNeverNamesVelocitty =
                !(lib'.hasInfix "velocitty" xdgList)
                  && !(lib'.hasInfix "velocitty" (on.environment.etc."xdg/xdg-terminals.list".text));

              # ── (e) tripwires. These fail if someone rewrites every kitty
              # in the tree, which breaks the contract in the OTHER direction.
              #
              # Read from the RENDERED config, not by grepping the source for
              # `"$terminal" = "kitty"`. That literal is gone now that the three
              # declarations derive from custom.terminal.user.package, and a
              # grep for it would have gone red for the wrong reason -- the
              # exact failure mode this gate exists to prevent. The rendered
              # read is also strictly stronger: it survives any refactor that
              # keeps the value correct.
              hyprTerminalStillKitty =
                (hmOf on).wayland.windowManager.hyprland.settings."$terminal" == "kitty";
              hyprTerminalStillKittyOff =
                (hmOf off).wayland.windowManager.hyprland.settings."$terminal" == "kitty";
              icewmTerminalStillKitty = lib'.hasInfix
                ''prog Terminal terminal "/run/current-system/sw/bin/kitty"''
                (icewmOf on);
              hyprScratchpadsStillKitty = lib'.hasInfix "kitty --class scratch-term" hyprSrc;

              # ── (f) read-write, so it stays off the MCP surface.
              notInMcp = !(lib'.hasInfix "oligarchy-system-term" (builtins.readFile ./.mcp.json));

              assertionCount = builtins.length on.assertions;
            };
            data = pkgs.writeText "terminal-contract.json" payload;
            offDesktopId = off.custom.terminal.user.desktopId;
            offXdgList = pkgs.writeText "xdg-terminals.list" xdgList;
            # Same shape, naming the decoy instead. The adversary leg below
            # swaps this in: see the comment there for why "take the list away"
            # cannot be the adversary leg.
            decoyDesktopId = "aaa-decoy.desktop";
            decoyXdgList = pkgs.writeText "xdg-terminals.list" (decoyDesktopId + "\n");
            onSystemPkg = on.custom.terminal.system.package;
          in
          pkgs.runCommand "terminal-contract"
            {
              # kitty is on PATH deliberately: kitty.desktop carries
              # TryExec=kitty, and an entry whose TryExec does not resolve is
              # INVALID, so without it the resolver silently falls through to
              # the decoy and this gate would measure the harness.
              nativeBuildInputs = [ pkgs.jq pkgs.xdg-terminal-exec pkgs.kitty pkgs.coreutils pkgs.gnugrep ];
              meta = with nixpkgs.lib; {
                description = "Assert velocitty is the system terminal, kitty stays the user default, the rewired call sites name the wrapper, and xdg-terminal-exec resolves kitty";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              j=${data}; cp "$j" $out/contract.json

              n=$(jq -r '.assertionCount' "$j")
              if [ "$n" -eq 0 ]; then
                echo "terminal-contract: the enabled config declares no assertions; inspected nothing" >&2
                exit 1
              fi

              fail=0
              want() {
                if [ "$(jq -r ".$1" "$j")" = true ]; then
                  echo "PASS  $1" | tee -a $out/report.txt
                else
                  echo "FAIL  $1 = $(jq -c ".$1" "$j")" | tee -a $out/report.txt >&2
                  fail=1
                fi
              }

              # If this one fails, every check under it is meaningless.
              want wrapperMovesWithToggle

              want offSystemIsUserTerminal
              want offSystemIsKitty
              want offInstallsNoVelocitty
              want offHasWrapper

              want onSystemIsVelocitty
              want onInstallsVelocitty
              want onUserStillKitty
              want offUserStillKitty
              want onTerminalEnvStillKitty
              want offTerminalEnvStillKitty

              want asherSystemIsVelocitty
              want asherUserStillKitty

              want updateDesktopUsesWrapper
              want updateDesktopDropsKitty
              want icewmRebuildUsesWrapper
              want icewmDropsFlaglessRebuild
              want ctlHasSystemTerminal
              want ctlRoutesSecuritySweeps
              want hyprUpdateBindHasTerminal
              want waybarUpdateUsesWrapper

              want xdgListMovesWithToggle
              want xdgOffInstallsNothing
              want xdgPackageInstalled
              want xdgListNamesUserTerminal
              want xdgHyprlandListAgrees
              want xdgListNeverNamesVelocitty

              want hyprTerminalStillKitty
              want hyprTerminalStillKittyOff
              want icewmTerminalStillKitty
              want hyprScratchpadsStillKitty

              want notInMcp

              # ── The half of the XDG contract that eval cannot see ─────────
              # A desktop id that names nothing fails SILENTLY: the resolver
              # just falls through to scanning every TerminalEmulator entry.
              # So check the file is really there, in the package, rather than
              # trusting the string. Done here and not in an assertion because
              # builtins.pathExists on a store path is import-from-derivation.
              kittyEntry=${pkgs.kitty}/share/applications/${offDesktopId}
              check() {
                if eval "$2"; then echo "PASS  $1" | tee -a $out/report.txt
                else echo "FAIL  $1" | tee -a $out/report.txt >&2; fail=1; fi
              }
              check xdgIdResolvesToARealEntry 'test -f "$kittyEntry"'
              check xdgEntryIsATerminalEmulator 'grep -q "TerminalEmulator" "$kittyEntry"'

              # The --hold asymmetry, machine-checked, because it is the whole
              # reason oligarchy-system-term cannot delegate to the spec: the
              # resolver honours --hold only via X-TerminalArgHold=, and when
              # the key is absent it reports that through a debug function
              # which is a no-op unless XTE__DEBUG is set.
              check xdgHoldWorksForUserTerminal \
                'grep -q "X-TerminalArgHold" "$kittyEntry"'
              check xdgHoldWouldSilentlyDropForSystem \
                '! grep -q "X-TerminalArgHold" ${onSystemPkg}/share/velocitty/velocitty.desktop'

              # ── And that the mechanism actually answers kitty ─────────────
              # Structural checks alone are what the windscribe rule forbids,
              # so run the real resolver. A DECOY entry sorts before kitty's,
              # so the adversary leg below can prove the LIST decided it and
              # not alphabetical luck -- which is exactly how kitty was
              # "winning" before this layer existed.
              mkdir -p xdg/applications xdg/etc
              cp "$kittyEntry" xdg/applications/
              cp "$kittyEntry" xdg/applications/aaa-decoy.desktop
              # install, not cp: store files are mode 444, so the adversary leg's
              # second placement cannot overwrite a copy made with cp.
              install -m0644 ${offXdgList} xdg/etc/xdg-terminals.list

              unset XDG_CURRENT_DESKTOP
              unset XDG_DATA_DIRS
              export XDG_DATA_HOME=$PWD/xdg XDG_DATA_DIRS=$PWD/xdg
              export XDG_CONFIG_HOME=$PWD/empty XDG_CONFIG_DIRS=$PWD/xdg/etc
              export HOME=$PWD/home XDG_CACHE_HOME=$PWD/cache
              mkdir -p "$HOME" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME"

              got=$(xdg-terminal-exec --print-id || true)
              if [ "$got" = "${offDesktopId}" ]; then
                echo "PASS  xdgResolverAnswersUserTerminal ($got)" | tee -a $out/report.txt
              else
                echo "FAIL  xdgResolverAnswersUserTerminal: got '$got'" | tee -a $out/report.txt >&2
                fail=1
              fi

              # Adversary leg: keep the list, POINT IT AT THE DECOY, and the
              # answer must follow it.
              #
              # The obvious adversary leg -- delete the list and require the
              # answer to change -- is unsound, and was the reason this gate
              # was red on a GitHub runner while green on the maintainer's
              # machine with a BYTE-IDENTICAL derivation. xdg-terminal-exec
              # enumerates candidates with `find -L` and sorts them nowhere
              # (grep the script: there is no `sort`), prepending each id so the
              # LAST one `readdir` yields wins. Readdir order for two names in
              # one directory is a function of the ext4 per-filesystem hash
              # seed, which is random per filesystem -- so "aaa-decoy sorts
              # before kitty" was never true, and which entry won the
              # no-list case was a coin flip decided by whose disk ran the test.
              #
              # Flipping the list's CONTENT instead is order-independent in both
              # directions: with a working list each leg has exactly one legal
              # answer, and if the list were ignored both legs would return the
              # same readdir-chosen id, so one of them would fail. That is the
              # anti-vacuity property the deleted leg was reaching for, without
              # the impurity.
              install -m0644 ${decoyXdgList} xdg/etc/xdg-terminals.list
              rm -rf "$XDG_CACHE_HOME"; mkdir -p "$XDG_CACHE_HOME"
              got2=$(xdg-terminal-exec --print-id || true)
              if [ "$got2" = "${decoyDesktopId}" ]; then
                echo "PASS  xdgResolverFollowsTheListNotTheOrdering ($got2)" | tee -a $out/report.txt
              else
                echo "FAIL  xdgResolverFollowsTheListNotTheOrdering: list named '${decoyDesktopId}', resolver answered '$got2'" \
                  | tee -a $out/report.txt >&2
                fail=1
              fi

              # And with no list at all the resolver must still answer SOMETHING
              # valid -- but deliberately not a specific id, because that is the
              # readdir coin flip described above. Asserting only that it stays
              # within the two entries we installed keeps the check honest.
              rm -f xdg/etc/xdg-terminals.list
              rm -rf "$XDG_CACHE_HOME"; mkdir -p "$XDG_CACHE_HOME"
              got3=$(xdg-terminal-exec --print-id || true)
              case "$got3" in
                "${offDesktopId}" | "${decoyDesktopId}")
                  echo "PASS  xdgResolverStillAnswersWithNoList ($got3; which one is readdir order, not asserted)" \
                    | tee -a $out/report.txt ;;
                *)
                  echo "FAIL  xdgResolverStillAnswersWithNoList: got '$got3'" | tee -a $out/report.txt >&2
                  fail=1 ;;
              esac

              [ "$fail" -eq 0 ] || { echo "terminal-contract: FAILED" >&2; exit 1; }
              echo "terminal-contract: velocitty is the system terminal; kitty is still the user default" \
                | tee $out/result
            '';

        iso = nixos-generators.nixosGenerate {
          inherit system;
          format = "install-iso";
          specialArgs = builtins.removeAttrs specialArgs [ "archibaldos" ];

          modules = isoModules;
        };

        default = self.packages.${system}.iso;

        # Standalone package too, so it can be pulled into a dev shell or run
        # directly on an already-installed system for a firmware check:
        #   nix run .#oligarchy-hw-detect
        oligarchy-hw-detect = oligarchyHwDetect;

        # Create a personal hosts/installed/ from an existing NixOS system,
        # and check it before rebuilding. Installed machines ship both.
        oligarchy-new-host = import ./installer/onboarding.nix { inherit pkgs; };
        oligarchy-doctor = (import ./installer/onboarding.nix { inherit pkgs; }).overrideAttrs (old: {
          meta = old.meta // { mainProgram = "oligarchy-doctor"; };
        });

        # Locale adoption tool — same shape, same reason:
        #   nix run .#oligarchy-adopt
        # Guarded by `nix build .#locale-adopt-fixtures`.
        oligarchy-adopt = oligarchyAdopt;

        # The installer from a TTY (also on the ISO):
        #   sudo nix run .#oligarchy-install -- --profile nixos-fw13 --user … --hostname …
        # Same job module the graphical installer runs; docs/installer.md.
        oligarchy-install = oligarchyInstall;

        # installer-unit — the Calamares job's 9 unit tests against the REAL
        # upstream nixos job of this nixpkgs, the generated settings.conf (the
        # target page shown, distroinstall in place of nixos, plain NixOS still
        # delegated), the drift guard failing a doctored upstream on purpose,
        # and oligarchy-install --dry-run. Seconds, no KVM.
        installer-unit = import ./tests/installer/unit.nix {
          inherit pkgs;
          cli = oligarchyInstall;
          hwDetect = oligarchyHwDetect;
          extensions = pkgs.callPackage ./installer/calamares/extensions.nix {
            distro = "Oligarchy";
            source = self;
            profiles = installerProfiles;
            defaultProfile = "nixos-generic";
            prepareHook = installerPrepareHook;
          };
        };

        # companion-cli-tests — oligarchy-companion against a fake companion:
        # enroll writes a commander.nix that evaluates to what ArchibaldOS's
        # companion module reads, deploy builds here and syncs back and
        # refuses to clobber an edit made on the companion, status drives
        # dsp-ctl. Stubs for ssh and the remote side; seconds, no KVM.
        companion-cli-tests = import ./tests/companions/cli.nix { inherit pkgs; };

        # dsp-netjack-tests — the DSP VM's audio path, run in the sandbox with
        # the units' own commands: the guest's JACK (dummy driver: no card
        # here), NetJack2 manager and router, a companion's netadapter, and
        # this host's dsp-netjack (PipeWire's netjack2 driver) against a
        # PipeWire daemon. A tone round-trips box -> guest engine -> box and
        # PipeWire app -> guest engine -> app; an idle host must not stall the
        # guest, and the same run without node.always-process must. Loopback
        # addresses, an engine stand-in, WirePlumber's PortConfig step done
        # by pw-cli. Under a minute, no KVM. tests/dsp-vm/netjack.nix.
        dsp-netjack-tests =
          let
            mini = modules: nixpkgs.lib.nixosSystem {
              inherit system;
              modules = [{ boot.isContainer = true; system.stateVersion = "25.11"; }] ++ modules;
            };
          in
          import ./tests/dsp-vm/netjack.nix {
            inherit pkgs;
            guest = nixpkgs.lib.nixosSystem {
              inherit system;
              modules = dspGuestModules ++ [{
                oligarchy.dspGuest = { address = "127.0.0.1"; hostAddress = "127.0.0.1"; sampleRate = 48000; period = 256; };
              }];
            };
            box = mini [
              archibaldos.nixosModules.netjack
              {
                networking.hostName = "box1";
                users.groups.audio = { };
                users.users.dsp = { isSystemUser = true; group = "audio"; };
                archibald.jack.user = "dsp";
                archibald.netjack = { role = "adapter"; address = "127.0.0.1"; };
              }
            ];
            host = mini [
              vm-manager.nixosModules.dsp-vm
              {
                custom.vm.dsp = {
                  enable = true;
                  network.routed.guestAddress = "127.0.0.1";
                  archibaldOS.netjack.clientName = "oligarchy";
                  archibaldOS.diskImage = "/nonexistent/dsp.qcow2";
                };
              }
            ];
            probe = pkgs.callPackage "${archibaldos}/tests/netjack2/probe.nix" { };
          };

        # USB scrcpy game-display wrapper. Same derivation the NixOS module
        # installs when custom.androidMirror.enable is set.
        #   nix run .#phone-mirror
        phone-mirror = android-mirror.packages.${system}.default;

        # Backplane — agentic hardware development workspace (GPUI desktop app,
        # local hub, STEP->GLB converter). Usable standalone via
        #   nix run github:ALH477/Oligarchy#backplane
        # or enabled system-wide with `custom.backplane.enable = true;`.
        backplane = pkgs.callPackage ./modules/backplane/package.nix {
          backplaneSrc = inputs.backplane;
        };

        # backplane-contract — eval-only contract gate for custom.backplane
        # (default-off posture, opt-in packages/env/hub service).
        #   nix build .#backplane-contract
        backplane-contract = import ./tests/backplane/contract.nix {
          inherit pkgs;
          hosts = self.nixosConfigurations;
          backplanePkg = self.packages.${system}.backplane;
        };

        # Haven self-hosted chat (AGPL-3.0 upstream, built unmodified). Same
        # derivation services.oligarchyHaven installs. `haven-smoke` boots it on loopback
        # and probes /api/version — the "it builds but won't start" gate.
        #   nix build .#haven
        #   nix build .#haven-smoke
        haven = haven.packages.${system}.default;
        haven-smoke = pkgs.callPackage ./modules/haven/tests/smoke.nix {
          haven = haven.packages.${system}.default;
        };

        # ════════════════════════════════════════════════════════════════════
        # Run the real Paper + Geyser + Floodgate stack in a scratch directory,
        # as the invoking user, without touching the system:
        #   nix run .#minecraft-server-dev -- --accept-eula
        #
        # This is the half `.#test-minecraft-server` cannot cover. That gate
        # stubs Paper — a test VM is offline and Paper ships Paperclip, which
        # downloads Mojang's server jar on first start — so it proves the
        # module's wiring and nothing about whether a Bedrock client actually
        # connects. Both share modules/minecraft-server/config.nix, so the
        # runner exercises the configuration the service will run.
        # ════════════════════════════════════════════════════════════════════
        minecraft-server-dev = pkgs.callPackage ./modules/minecraft-server/dev-run.nix { };

        # ════════════════════════════════════════════════════════════════════
        # DCL schema/value gate (§13 of docs/demod-config-layer-spec.md).
        # Pure evaluation -- no KVM, no closure -- so unlike the VM gates this
        # one is cheap enough to run on every change:
        #   nix build .#dcl-check
        #
        # The spec's §13 shells out to a `dmc-validate` binary built from
        # libdmc, which does not exist yet. This is the Nix half of the same
        # gate and it must stay in agreement with libdmc once that lands: any
        # check one side makes and the other does not is a values.json that
        # passes the build and quarantines on the device.
        #
        # Evaluated, not run in a builder, so a failure names the offending
        # option at eval time instead of burying it in build output.
        # ════════════════════════════════════════════════════════════════════
        dcl-check =
          let
            lib' = nixpkgs.lib;
            unit = import ./modules/dcl/test.nix { lib = lib'; };
            module = import ./modules/dcl/module-test.nix { lib = lib'; };
            failures = unit.failures ++ module.failures;
          in
          if failures != [ ] then
            throw
              ("dcl-check FAILED (${toString (builtins.length failures)} of "
                + "${toString (unit.total + module.total)}):\n"
                + lib'.concatMapStringsSep "\n" (f: "  - ${f.name}") failures)
          else
            pkgs.runCommand "dcl-check"
              {
                meta = with nixpkgs.lib; {
                  description = "DCL schema + value validation gate (pure eval)";
                  platforms = platforms.linux;
                };
              } ''
              mkdir -p $out
              echo "DCL: ${toString unit.passed}/${toString unit.total} library tests passed" | tee $out/report.txt
              echo "DCL: ${toString module.passed}/${toString module.total} module tests passed" | tee -a $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # MCP self-audit build gate — runs the ports-sec `mcp_self_audit`
        # tool from the sub-flake against the sub-flake's own source tree. It
        # fails the build if any forbidden pattern (TcpListener, reqwest
        # outside ports-sec, etc.) is found in the workspace, or if .mcp.json
        # contains a URL/HTTP transport entry. Mirrors the `malwareScan`
        # precedent. Run on demand:  nix build .#mcp-self-audit
        #
        # Defined here rather than re-exported from the sub-flake because only
        # this flake can see the repo-root `.mcp.json`. The sub-flake's own
        # `mcpSelfAudit` runs the same source scan but reports the .mcp.json leg
        # as SKIPPED, since standalone it has no repo root above it.
        # ════════════════════════════════════════════════════════════════════
        mcp-self-audit = pkgs.runCommand "oligarchy-mcp-self-audit"
          {
            nativeBuildInputs = [ mcp-servers.packages.${system}."oligarchy-ports-sec-mcp" ];
            meta = with nixpkgs.lib; {
              description = "MCP self-audit build gate — forbidden socket patterns + .mcp.json transports";
              license = licenses.mit;
              platforms = platforms.linux;
            };
          }
          ''
            mkdir -p $out
            export OLIGARCHY_MCP_WORKSPACE=${./modules/mcp-servers}
            export OLIGARCHY_MCP_JSON=${./.mcp.json}
            oligarchy-ports-sec-mcp --self-audit > $out/report.txt 2>&1 || {
              echo "mcp-self-audit FAILED — see $out/report.txt" >&2
              cat $out/report.txt
              exit 1
            }
            cat $out/report.txt
          '';

        # ════════════════════════════════════════════════════════════════════
        # Plugin runtime gates. Kept out of `checks` for the same reason as
        # malwareScan — they are slow and need KVM — and re-exported here
        # rather than left in the sub-flake so `nix build .#plugins-*` is the
        # one place the distro's build gates are listed. The tests themselves,
        # and the argument for why only a booted kernel can prove the W^X split
        # is enforced, live beside them in modules/oligarchy-plugins/flake.nix.
        # ════════════════════════════════════════════════════════════════════
        plugins-wx-enforcement = oligarchy-plugins.checks.${system}.wx-enforcement;
        plugins-policy-refusal = oligarchy-plugins.checks.${system}.policy-refusal;
        plugins-signed-install = oligarchy-plugins.checks.${system}.signed-install;
        plugins-tier1-runtime = oligarchy-plugins.checks.${system}.tier1-runtime;
        # Needs nested virtualisation on the builder: a microVM inside the test
        # VM. `cat /sys/module/kvm_amd/parameters/nested` must be 1 (or the Intel
        # equivalent), otherwise the inner guest falls back to emulation and the
        # boot budget stops meaning anything.
        plugins-tier2-runtime = oligarchy-plugins.checks.${system}.tier2-runtime;

        # ════════════════════════════════════════════════════════════════════
        # P2P substituter gates. Same reasoning as the plugin gates above: real
        # gates, slow (each boots a VM and runs a real substitution), so they
        # live in `packages` and are run on demand rather than by
        # `nix flake check`.
        #
        # `p2p-signature-refusal` is the one that matters. It asserts that the
        # substituter URI this module registers carries no `trusted=` parameter
        # — the flag that makes Nix accept paths signed by no trusted key,
        # silently and with exit 0. Reproduced on real hardware; see
        # docs/p2p-substituter-roadmap.md §2.1 spike 11.
        # ════════════════════════════════════════════════════════════════════
        p2p-substituter-protocol = oligarchy-p2p.checks.${system}.substituter-protocol;
        p2p-signature-refusal = oligarchy-p2p.checks.${system}.signature-refusal;
        p2p-artifact-cache = oligarchy-p2p.checks.${system}.artifact-cache;
        # The repo's first MULTI-NODE VM test. Two machines, one artifact, and
        # a leecher whose only possible source is the seeder — no upstream that
        # resolves, nothing in its store, an empty cache.
        p2p-two-node = oligarchy-p2p.checks.${system}.two-node;
        # BitTorrent. The swarm gate also asserts the NEGATIVE case — that a
        # below-threshold artifact stays out of a swarm — because this closure's
        # median NAR is 355 KiB and a swarm per NAR would be pathological.
        p2p-swarm = oligarchy-p2p.checks.${system}.swarm;
        # The claim that P2P is an enhancement and never a requirement, asserted
        # rather than stated: every peer lookup fails and the build still works.
        p2p-no-peer-fallback = oligarchy-p2p.checks.${system}.no-peer-fallback;
        # Stage 5: a host seeds what it BUILT, not only what it fetched. The
        # first gate here in which a peer supplies metadata it MINTED, so it is
        # also the first that has to prove a consumer refuses that metadata
        # when the key behind it is not trusted.
        p2p-local-signing = oligarchy-p2p.checks.${system}.local-signing;
        # Stage 6: Nix cannot scope a signing key to a set of store paths, so
        # this adapter does. Same peer, same key, same signature — one package
        # is granted and one is not, and only the scope check can tell them
        # apart.
        p2p-peer-scope = oligarchy-p2p.checks.${system}.peer-scope;
        # Stage 6: the daemon's own assertions, and — the real content — that
        # each one FAILS when its guarantee is broken. Every bug this subsystem
        # shipped was one a passing test could not distinguish from working.
        p2p-selftest = oligarchy-p2p.checks.${system}.selftest;

        # ════════════════════════════════════════════════════════════════════
        # Malware Shield build gate — scans the FULL system closure with pinned,
        # offline YARA rules (vendored starters + the yara-rules input). Fails
        # the build if a signature hits. Deliberately NOT in `checks` (a
        # closure-sized YARA sweep is slow on this machine and `nix flake check`
        # already builds the toplevel). Run on demand:  nix build .#malwareScan
        # ════════════════════════════════════════════════════════════════════
        malwareScan =
          let
            toplevel = self.nixosConfigurations.nixos.config.system.build.toplevel;
          in
          pkgs.runCommand "oligarchy-malware-scan"
            {
              nativeBuildInputs = [ pkgs.yara ];
              # Realize the whole runtime closure so YARA sees every store path.
              exportReferencesGraph = [ "closure" toplevel ];
            }
            ''
              echo "Scanning system closure with pinned YARA rules..."
              rules="${./modules/security/yara-rules}"
              hits=0
              # Vendored rules over every path in the closure. The upstream
              # yara-rules tree contains rules with external-variable deps that
              # won't compile standalone, so the gate uses the vendored set that
              # is guaranteed to compile; extend deliberately from the pinned
              # yara-rules input (${yara-rules}).
              for rulefile in "$rules"/*.yar; do
                while IFS= read -r path; do
                  [ -e "$path" ] || continue
                  if yara -w -r "$rulefile" "$path" 2>/dev/null | grep -q .; then
                    echo "MALWARE SIGNATURE MATCH: $rulefile in $path"
                    hits=$((hits+1))
                  fi
                done < <(grep '^/nix/store' closure | sort -u)
              done
              if [ "$hits" -gt 0 ]; then
                echo "Build gate FAILED: $hits signature match(es) in the closure." >&2
                exit 1
              fi
              echo "Clean: no signatures in the system closure."
              touch $out
            '';

        # ════════════════════════════════════════════════════════════════════
        # Forge agent-catalog gate — every catalogued agent still renders a
        # flake that is valid Nix.
        #
        # WHAT THIS CATCHES THAT THE UNIT TESTS DO NOT. forge-core's tests
        # assert on substrings of the rendered text, which cannot tell
        # well-formed-looking output from output that actually parses. The two
        # ways this generator breaks are exactly the two a substring check
        # misses: a template edit that emits syntactically invalid Nix, and an
        # `inputs` block that disagrees with the `outputs` function signature
        # (declare an input the function does not accept, or accept one never
        # declared, and Nix rejects the flake).
        #
        # Renders rather than builds, deliberately. `oligarchy-forge build`
        # needs a container runtime and network access to fetch each agent's
        # upstream flake; neither is available in a Nix build sandbox, and
        # requiring them would make this gate unrunnable rather than slow. The
        # `render` verb exists for this.
        #
        # Run on demand:  nix build .#forge-catalog
        # ════════════════════════════════════════════════════════════════════
        forge-catalog =
          let
            forge = oligarchy-forge.packages.${system}.oligarchy-forge;
            # The agents CI reviews with, plus the two lazily-installed ones,
            # so a template change cannot break a catalog entry unnoticed.
            agents = [ "oh-my-pi" "claude" "hermes" "opencode" "codex" ];
          in
          pkgs.runCommand "oligarchy-forge-catalog"
            {
              nativeBuildInputs = [ forge pkgs.nix ];
              meta = with nixpkgs.lib; {
                description = "Assert every forge agent renders a parseable flake";
                license = licenses.mit;
                platforms = platforms.linux;
              };
            }
            ''
              # nix-instantiate --parse only reads and parses; point its state
              # and store at the build dir anyway so it can never reach for a
              # daemon socket the sandbox does not have.
              export NIX_STATE_DIR="$PWD/nix-state"
              export NIX_STORE_DIR="$PWD/nix-store"
              export HOME="$PWD"
              mkdir -p "$NIX_STATE_DIR" "$NIX_STORE_DIR" work
              cd work

              fail=0
              for agent in ${nixpkgs.lib.concatStringsSep " " agents}; do
                printf '[project]\nname = "catalog-%s"\nagents = ["%s"]\n' \
                  "$agent" "$agent" > oligarchy-forge.toml

                if ! oligarchy-forge render > flake.nix 2> render.err; then
                  echo "FAIL  $agent — render failed:" >&2
                  cat render.err >&2
                  fail=1
                  continue
                fi

                if ! nix-instantiate --parse flake.nix > /dev/null 2> parse.err; then
                  echo "FAIL  $agent — rendered flake is not valid Nix:" >&2
                  cat parse.err >&2
                  echo "--- rendered ---" >&2
                  cat flake.nix >&2
                  fail=1
                  continue
                fi

                echo "PASS  $agent"
              done

              # A gate that inspected nothing is a failure, not a pass — the
              # same rule mcp_self_audit and the p2p selftest follow. An empty
              # agent list here would otherwise report success forever.
              if [ ${toString (builtins.length agents)} -eq 0 ]; then
                echo "FAIL: the agent list is empty; this gate checked nothing." >&2
                exit 1
              fi

              [ "$fail" -eq 0 ] || exit 1
              mkdir -p $out
              echo "all ${toString (builtins.length agents)} catalogued agents render valid Nix" > $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # Gamepad BLE bond-finisher unit tests.
        #
        # `hog_finish_bond.py`'s `classify` allowlist is what decides which
        # BlueZ device the root oneshot will call a Just-Works `Pair()` on, so
        # a widened match there silently pairs keyboards and audio sinks. These
        # stdlib unittest cases are the only gate on that allowlist, and they
        # need neither D-Bus nor KVM.
        #
        # What this gate does NOT cover, despite the name: it is a Bluetooth
        # bonding-POLICY gate, not a gamepad-FUNCTION gate. It never loads
        # hid_xpadneo, opens an evdev node, reads a HID descriptor, or checks
        # that a bonded pad delivers input at all — it would pass green with
        # xpadneo absent from the kernel entirely. The whole post-bond
        # driver/quirks/input path (see modules/gamepad-bluetooth/default.nix's
        # header comment on the xpadneo GameSir-Nova misclassification) is
        # unmeasured here on purpose: a real input assertion needs physical BLE
        # hardware and cannot run in a VM, so per CLAUDE.md's gate rule this
        # comment names the gap instead of a gate implying a guarantee it can't
        # give. `gamepad-bond-policy-tests` would be a more honest name for
        # this attribute; not renamed here because it's load-bearing in
        # CLAUDE.md, docs and muscle memory — a rename is a separate call.
        #
        # Since then it also covers `--diagnose`'s pure halves — which event
        # nodes count as a pad, which udev rules are considered installed, and
        # that no diagnostic argv can mutate bond state. That last one matters:
        # the whole point of the verb is to be safe to run blind on a machine
        # whose pad is already misbehaving.
        #
        # Still not covered, and this is the gap that actually bit: whether the
        # xpadneo udev rules are PRESENT in a built system. nixpkgs' xpadneo
        # derivation installs the kernel module alone, so for as long as this
        # repo relied on `hardware.xpadneo.enable` the pad bonded, bound, logged
        # a flawless probe and delivered nothing to games, because
        # 70-xpadneo-disable-hidraw.rules was never installed and SDL's HIDAPI
        # backend claimed the pad through the raw node. Nothing here would have
        # noticed. The guard that exists now lives in the rules derivation
        # itself (modules/gamepad-bluetooth/default.nix): it fails the build if
        # either rule file is absent from upstream's source tree, so an upstream
        # layout change can no longer install less and stay quiet.
        #
        # Run on demand:  nix build .#gamepad-bluetooth-tests
        # ════════════════════════════════════════════════════════════════════
        gamepad-bluetooth-tests =
          pkgs.runCommand "gamepad-bluetooth-tests"
            {
              nativeBuildInputs = [ pkgs.python3 ];
              meta = with nixpkgs.lib; {
                description = "Run the gamepad BLE bond-finisher unit tests";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              # Reference the module directory, not the flake root, so this gate
              # depends on those files alone. test_hog_finish_bond.py does
              # `from hog_finish_bond import ...`, so both must share a cwd.
              mkdir -p work
              cp ${./modules/gamepad-bluetooth}/*.py work/
              cd work
              export PYTHONDONTWRITEBYTECODE=1
              # Keep the log and the exit status independent of each other:
              # a pipeline's status is the LAST command's, so `| tee` would
              # hand this shell tee's success unless PIPESTATUS is consulted.
              # Redirecting instead makes the failure path unambiguous.
              python3 -m unittest -v > unittest.log 2>&1 || { cat unittest.log; exit 1; }
              cat unittest.log
              # A gate that inspected nothing is a FAIL (same rule as
              # mcp_self_audit): a rename that breaks discovery must not pass.
              # This MUST be an `if`, not `test -n "$ran" && test "$ran" -gt 0`:
              # under `set -e` a failing non-final command in an `&&` list only
              # short-circuits the list, and a list that ends up false is not
              # an errexit trigger — so an empty $ran passed the build green.
              ran=$(sed -n 's/^Ran \([0-9]*\) tests\?.*/\1/p' unittest.log)
              if [ -z "$ran" ] || [ "$ran" -le 0 ]; then
                echo "gamepad-bluetooth-tests: no 'Ran N tests' line found; inspected nothing" >&2
                exit 1
              fi
              mkdir -p $out
              cp unittest.log $out/
              echo "ran $ran unit tests" > $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # Xbox pad desktop binds (home/scripts/xbox-binds.py) unit tests.
        #
        # The pure halves are the whole correctness story: the button->key
        # table, the Guide-chord Super composition (including which keys are
        # EXCLUDED so a Guide slip cannot become Super+Escape = logout), the
        # stick deadzone / rstick scaling / trigger notch thresholds, and the
        # /proc/bus/input/devices pad finder (keyed on VID:PID + js handler,
        # never on the name). The gate also asserts the passive-read
        # invariant: no EVIOCGRAB anywhere in the module's CODE (docstrings
        # are stripped first — the docstring names the ioctl to say it is
        # never called).
        #
        # What is NOT measured, stated rather than implied: that a translated
        # event actually reaches Hyprland as a bind. That needs /dev/uinput
        # plus a running compositor, neither of which a sandbox has. The
        # wiring (Super+F7 bind, waybar module, .local/bin install) is
        # covered by evaluation of nixos-asher in the eval lane instead.
        #
        # The test file does `import xbox_binds`, so the script is copied
        # under its importable name beside it — same cwd trick as the
        # gamepad-bluetooth gate above.
        #
        # Run on demand:  nix build .#xbox-binds-tests
        # ════════════════════════════════════════════════════════════════════
        xbox-binds-tests =
          pkgs.runCommand "xbox-binds-tests"
            {
              nativeBuildInputs = [ pkgs.python3 ];
              meta = with nixpkgs.lib; {
                description = "Run the xbox-binds mapping unit tests";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p work
              # The test file does `import xbox_binds`, so the script is
              # copied under its importable name; the test file keeps its
              # test_*.py name only because the cp destination below is
              # explicit — discovery is not used.
              cp ${./home/scripts/xbox-binds.py} work/xbox_binds.py
              cp ${./home/scripts/test_xbox_binds.py} work/test_xbox_binds.py
              cd work
              export PYTHONDONTWRITEBYTECODE=1
              # PYTHONPATH=. : `python3 -m unittest <module>` does not put
              # the cwd on sys.path in the nix sandbox python; be explicit.
              PYTHONPATH=. python3 -m unittest -v test_xbox_binds > unittest.log 2>&1 || { cat unittest.log; exit 1; }
              cat unittest.log
              ran=$(sed -n 's/^Ran \([0-9]*\) tests\?.*/\1/p' unittest.log)
              if [ -z "$ran" ] || [ "$ran" -le 0 ]; then
                echo "xbox-binds-tests: no 'Ran N tests' line found; inspected nothing" >&2
                exit 1
              fi
              mkdir -p $out
              cp unittest.log $out/
              echo "ran $ran unit tests" > $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # "A rebuild must not kill the session" — eval-only gate.
        #
        # boot-intro-player.service used to tear down the live Hyprland session
        # on every `nixos-rebuild switch`: switch-to-configuration restarts each
        # active target after activation, a finished Type=oneshot without
        # RemainAfterExit is inactive (dead), so multi-user.target started it
        # again — and TTYVHangup on /dev/tty1 took the compositor's VT with it.
        # Anything else that ever claims tty1 can reproduce that exact failure,
        # so the rule is checked over EVERY unit with TTYPath = /dev/tty1
        # rather than over that one unit by name.
        #
        # A tty1 unit must carry THREE, because each covers a different start
        # path: RemainAfterExit (the target restart finds nothing to do),
        # restartIfChanged = false (a changed unit file is not force-restarted),
        # and a PID 1 Condition* (evaluated before any exec context exists, so
        # it can decline BEFORE the vhangup — which is why the old
        # ExecCondition could not work).
        #
        # A FOURTH is required of the units that actually hang up the VT, i.e.
        # those with serviceConfig.TTYVHangup: specifically the live-session
        # guard ConditionPathExistsGlob = "!/run/systemd/sessions/*". It is
        # keyed on TTYVHangup rather than on "holds tty1" because TTYVHangup is
        # the primitive that does the damage — it is EXEC CONTEXT, applied by
        # the service manager as it sets up the process, which is after every
        # Condition* has passed and after ExecCondition would have run, so
        # nothing inside the unit's own command sequence can prevent it. A tty1
        # unit that never hangs up the VT cannot reproduce this failure and is
        # not asked for the guard.
        #
        # The fourth is separate from the third on purpose. "Some Condition*"
        # is satisfied by a once-per-boot stamp, which encodes "this boot
        # already attempted it" — NOT "a session is live". Two ordinary paths
        # slip through that: the very switch that first deploys the unit (old
        # oneshot inactive, stamp never written) and a user enabling the
        # service from inside a live session (brand-new unit, stampless boot).
        # Both kill the desktop. logind writes one file per session under
        # /run/systemd/sessions, so the negated glob is the condition that
        # actually asks "is anybody logged in"; at boot the unit runs before
        # the display manager, nothing matches, and the intro still plays.
        # Checking for the exact string is deliberate: a gate that accepts any
        # Condition* here is the gate that shipped the bug. The glob string is
        # the accepted implementation, not merely an example.
        #
        # greetd is the one exemption: it is the unit that legitimately owns
        # tty1, and its own protection is restartIfChanged = false, asserted
        # separately here.
        #
        # No KVM, no closure — but it does evaluate the whole system config.
        # Run on demand:  nix build .#session-survives-switch
        # ════════════════════════════════════════════════════════════════════

        # ════════════════════════════════════════════════════════════════════
        # gc-contract — custom.gc's eval-time half.
        #
        # Two things only an eval gate can establish, and one it must not be
        # mistaken for. It proves (a) the disabled state is genuinely inert,
        # which is the claim that lets the ISO skip a mkForce, and (b) every
        # refusal in the option set actually refuses — each bad configuration
        # is evaluated and its assertion must come back FALSE.
        #
        # What it explicitly does NOT prove is that the collector deletes the
        # right things: that lives in .#test-gc, because an eval-only gate
        # over a deleter is exactly the windscribe-app failure mode — eight
        # green structural assertions over a subsystem that did not work.
        #
        # Like session-survives-switch this must extendModules the subsystem
        # ON: custom.gc defaults off, so a gate reading the bare host config
        # would inspect no unit and pass green. The anti-vacuity checks below
        # are what stop that happening quietly.
        #
        # Single host, one evaluation, so it belongs in `packages` rather than
        # legacyPackages — it costs roughly what `nix flake check` already pays.
        # Run on demand:  nix build .#gc-contract
        # ════════════════════════════════════════════════════════════════════
        gc-contract =
          let
            lib' = nixpkgs.lib;
            base = self.nixosConfigurations.nixos;
            with' = ms: (base.extendModules { modules = ms; }).config;

            off = base.config;
            on = with' [{ custom.gc.enable = true; }];
            onRun = with' [{ custom.gc = { enable = true; dryRun = false; }; }];
            onTimer = with' [{ custom.gc = { enable = true; timer.enable = true; }; }];

            # Each entry is a configuration that MUST be refused, and the
            # number of its assertions that come back false. Anything other
            # than exactly one means the wrong rule fired, or two did.
            refusals = {
              relativeRoot = [{ custom.gc = { enable = true; roots = [ "relative/path" ]; }; }];
              slashRoot = [{ custom.gc = { enable = true; roots = [ "/" ]; }; }];
              rootInsideDeny = [{ custom.gc = { enable = true; roots = [ "/var/lib/oligarchy/plugins/x" ]; }; }];
              workspaceNoRoots = [{ custom.gc = { enable = true; workspace.enable = true; }; }];
              preserveNonEmpty = [{ custom.gc = { enable = true; preserve = [ "/tmp/x" ]; }; }];
            };
            failedCount = ms:
              builtins.length (builtins.filter (a: !a.assertion) (with' ms).assertions);

            # A clean configuration must fail nothing, or the refusals above
            # prove only that the module refuses everything.
            good = with' [{ custom.gc = { enable = true; roots = [ "/home/asher/Documents/oligarchy2" ]; }; }];

            denyOf = (on.custom.gc.extraDeny or [ ]);
            execStart = onRun.systemd.services.oligarchy-gc.serviceConfig.ExecStart;

            payload = builtins.toJSON {
              # (a) the disabled state — the ISO claim
              disabledNoUnit = !(off.systemd.services ? oligarchy-gc);
              disabledNoTimer = !(off.systemd.timers ? oligarchy-gc);
              disabledNoPackage =
                !(lib'.any (p: (p.name or "") == "oligarchy-gc") off.environment.systemPackages);

              # the enabled state, and that the timer stays opt-in on top
              enabledHasUnit = on.systemd.services ? oligarchy-gc;
              enabledTimerStillOff = !(on.systemd.timers ? oligarchy-gc);
              timerAppearsWhenAsked = onTimer.systemd.timers ? oligarchy-gc;

              # dryRun is the default, and the unit runs `gate` rather than
              # `run` so enabling it before soaking cannot delete anything.
              dryRunDefaultsTrue = on.custom.gc.dryRun;
              unitRunsGate = lib'.hasSuffix " gate" execStart;

              # the collector is never reachable from the read-only MCP surface
              notInMcp = !(lib'.hasInfix "oligarchy-gc" (builtins.readFile ./.mcp.json));

              # (b) the refusals
              goodConfigFailsNothing = failedCount [{ custom.gc = { enable = true; roots = [ "/home/asher/Documents/oligarchy2" ]; }; }] == 0;

              # A root is ALLOWED to contain a denied path — that is what
              # extraDeny is for ("collect under /srv/work but never
              # /srv/work/keep"), and ~/Documents containing the two private
              # DeMoD Secure Protocol trees is the real-world case. The
              # traversal prunes them; .#test-gc proves the denied subtree
              # survives a real collection.
              rootMayContainDeny = failedCount [{ custom.gc = { enable = true; roots = [ "/home/asher/Documents" ]; }; }] == 0;
              refusals = lib'.mapAttrs (_: ms: failedCount ms) refusals;

              # anti-vacuity: the gate must actually be looking at something
              assertionCount = builtins.length good.assertions;
              inspected = builtins.attrNames refusals;
            };
            data = pkgs.writeText "gc-contract.json" payload;
          in
          pkgs.runCommand "gc-contract"
            {
              nativeBuildInputs = [ pkgs.jq ];
              meta = with nixpkgs.lib; {
                description = "Assert custom.gc is inert when off and refuses every unsafe configuration";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              j=${data}; cp "$j" $out/contract.json

              # A gate that inspected nothing is a FAIL — same rule as
              # session-survives-switch and mcp_self_audit. custom.gc defaults
              # off, so this is the check that catches an extendModules that
              # stopped reaching the module.
              n=$(jq -r '.assertionCount' "$j")
              if [ "$n" -eq 0 ]; then
                echo "gc-contract: the enabled config declares no assertions; inspected nothing" >&2
                exit 1
              fi

              fail=0
              want() {
                if [ "$(jq -r ".$1" "$j")" = true ]; then
                  echo "PASS  $1" | tee -a $out/report.txt
                else
                  echo "FAIL  $1 = $(jq -c ".$1" "$j")" | tee -a $out/report.txt >&2
                  fail=1
                fi
              }

              want disabledNoUnit
              want disabledNoTimer
              want disabledNoPackage
              want enabledHasUnit
              want enabledTimerStillOff
              want timerAppearsWhenAsked
              want dryRunDefaultsTrue
              want unitRunsGate
              want notInMcp
              want goodConfigFailsNothing
              want rootMayContainDeny

              # Every named bad configuration must trip EXACTLY ONE assertion.
              # Zero means the refusal is gone; more than one means the rules
              # overlap and the message the operator sees is not the one that
              # describes their mistake.
              while IFS=$'\t' read -r name count; do
                if [ "$count" -eq 1 ]; then
                  echo "PASS  refuses $name" | tee -a $out/report.txt
                else
                  echo "FAIL  refuses $name: $count assertions fired, expected 1" | tee -a $out/report.txt >&2
                  fail=1
                fi
              done < <(jq -r '.refusals | to_entries[] | [.key, (.value|tostring)] | @tsv' "$j")

              [ "$fail" -eq 0 ] || { echo "gc-contract: FAILED" >&2; exit 1; }
              echo "gc-contract: 16 checks passed" | tee -a $out/report.txt
            '';

        session-survives-switch =
          let
            lib' = nixpkgs.lib;
            # extendModules, not the bare config: this is a PURE eval, so the
            # fresh-clone defaults apply and services.boot-intro.enable is
            # false — the unit this gate exists for would not exist, and the
            # gate would pass green having inspected only greetd (it did,
            # first time round). Force the intro on so its unit is always in
            # the inspected set; the require-by-name check below is what
            # makes that failure impossible to repeat quietly.
            services =
              (self.nixosConfigurations.nixos.extendModules {
                modules = [{ services.boot-intro.enable = true; }];
              }).config.systemd.services;

            # RemainAfterExit reaches the generator as a bool from Nix but as a
            # systemd boolean string from anything that writes the unit file by
            # hand; normalise rather than trust one shape.
            asBool = v:
              if builtins.isBool v then v
              else if v == null then false
              else lib'.elem (lib'.toLower (toString v)) [ "yes" "true" "on" "1" ];

            tty1 = lib'.filterAttrs
              (_: svc: (svc.serviceConfig.TTYPath or null) == "/dev/tty1")
              services;

            # The exact live-session guard, not "any Condition*". unitConfig
            # values reach here as a string from Nix but a list is legal for
            # repeated Condition* lines, so accept either shape.
            liveSessionGlob = "!/run/systemd/sessions/*";
            hasLiveSessionGuard = svc:
              let v = (svc.unitConfig or { }).ConditionPathExistsGlob or null; in
              if builtins.isList v then lib'.elem liveSessionGlob v
              else v == liveSessionGlob;

            payload = builtins.toJSON {
              tty1Units = lib'.mapAttrs
                (_: svc: {
                  remainAfterExit = asBool (svc.serviceConfig.RemainAfterExit or false);
                  # The primitive the live-session guard exists for. Same
                  # bool-or-systemd-string normalisation as RemainAfterExit.
                  ttyVHangup = asBool (svc.serviceConfig.TTYVHangup or false);
                  restartIfChanged = svc.restartIfChanged;
                  hasCondition = lib'.any
                    (k: lib'.hasPrefix "Condition" k)
                    (builtins.attrNames (svc.unitConfig or { }));
                  liveSessionGuard = hasLiveSessionGuard svc;
                })
                tty1;
              greetdRestartIfChanged = services.greetd.restartIfChanged or null;
            };

            units = pkgs.writeText "session-tty1-units.json" payload;
          in
          pkgs.runCommand "session-survives-switch"
            {
              nativeBuildInputs = [ pkgs.jq ];
              meta = with nixpkgs.lib; {
                description = "Assert no tty1 unit but greetd can vhangup the session on a switch";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              units=${units}

              # A gate that inspected nothing is a FAIL (same rule as
              # mcp_self_audit and forge-catalog): if the TTYPath filter ever
              # stops matching — an option rename, a unit moved to a different
              # VT — this must go red rather than green-on-empty.
              count=$(jq '.tty1Units | length' "$units")
              if [ "$count" -eq 0 ]; then
                echo "session-survives-switch: no unit with TTYPath=/dev/tty1; inspected nothing" >&2
                exit 1
              fi

              # The unit this gate was written for must be among what it
              # inspected, or the TTYPath filter (or the extendModules above)
              # has silently stopped reaching it.
              if ! jq -e '.tty1Units["boot-intro-player"]' "$units" >/dev/null; then
                echo "session-survives-switch: boot-intro-player not inspected; the gate is not looking at the unit it guards" >&2
                exit 1
              fi

              jq -r '.tty1Units | to_entries[]
                     | "\(.key)\tRemainAfterExit=\(.value.remainAfterExit)\trestartIfChanged=\(.value.restartIfChanged)\tCondition*=\(.value.hasCondition)\tTTYVHangup=\(.value.ttyVHangup)\tliveSessionGuard=\(.value.liveSessionGuard)"' \
                "$units" | tee $out/report.txt

              fail=0
              while IFS= read -r name; do
                if [ "$name" = "greetd" ]; then continue; fi
                bad=$(jq -r --arg n "$name" '
                  .tty1Units[$n]
                  | [ (if .remainAfterExit then empty else "RemainAfterExit" end)
                    , (if .restartIfChanged then "restartIfChanged=false" else empty end)
                    , (if .hasCondition then empty else "a Condition* in unitConfig" end)
                    , (if (.ttyVHangup | not) or .liveSessionGuard then empty else "unitConfig.ConditionPathExistsGlob = \"!/run/systemd/sessions/*\" (required because this unit sets TTYVHangup: that is exec context, applied by the service manager after every Condition* has passed and after ExecCondition would have run, so nothing inside the unit can stop it — and a once-per-boot stamp alone still vhangups a live session on the switch that first deploys the unit)" end)
                    ] | join(", ")' "$units")
                if [ -n "$bad" ]; then
                  echo "FAIL  $name holds /dev/tty1 and is missing: $bad" >&2
                  fail=1
                else
                  echo "PASS  $name"
                fi
              done < <(jq -r '.tty1Units | keys[]' "$units")

              # greetd owns tty1 on purpose; restarting it kills the Hyprland
              # session it spawned (not a separately-managed logind session),
              # which is the crash configuration.nix's restartIfChanged=false
              # exists to prevent.
              greetd=$(jq -r '.greetdRestartIfChanged' "$units")
              echo "greetd.restartIfChanged=$greetd" >> $out/report.txt
              if [ "$greetd" != "false" ]; then
                echo "FAIL  greetd.restartIfChanged is '$greetd', expected false" >&2
                fail=1
              fi

              [ "$fail" -eq 0 ] || exit 1
              echo "inspected $count unit(s) on /dev/tty1" >> $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # custom.screensaver — the Exsecutor engine and its viewer pipeline.
        #
        # What the subsystem DOES is render frames and get them onto a
        # screen, so that is what this runs:
        #
        #   1. BOTH builds of somnium -- the freestanding reference build
        #      (packages.somnium) and the C-backend build the module ships
        #      by default, with the module's default cflags -- render every
        #      effect fixture byte-identical to exsecutor's own goldens
        #      (written by its independent oracle), and refuse every bad
        #      request with exit 1 and zero bytes. The C build agreeing with
        #      the reference on the float effects (abyssus, signum) is the
        #      -ffp-contract=off claim, measured.
        #   2. The host's request encoder -- the bash in script.nix --
        #      produces byte-identical requests to exsecutor's fixture inputs,
        #      and the model it appends for the logo is exsecutor's.
        #   3. The REAL oligarchy-screensaver pipeline into the real mpv with
        #      the real argv plus --vo=null, twice: once across three
        #      effects, once on the logo alone (the path that pipes the 3D
        #      model after the request). mpv must report a 160x100 rgb24
        #      video output, and the command must EXIT when mpv does -- the
        #      producer loop's `|| return 0`; without it this derivation
        #      hangs until `timeout`.
        #   4. --stop-screensaver=no is in the argv (script.nix: without it
        #      mpv inhibits idle and hypridle never locks).
        #
        # Plus a measurement, reported and NOT asserted: frames per second
        # per effect for each build, stdout to /dev/null -- the number to
        # choose custom.screensaver.fps and `backend` against.
        #
        # Unmeasured here: anything a compositor or GPU does -- the window
        # rule, fullscreen on the right monitor, mpv's GPU scaling, hypridle
        # firing the listener. Those need a Wayland session.
        #
        # Run on demand:  nix build .#screensaver-tests
        # ════════════════════════════════════════════════════════════════════
        screensaver-tests =
          let
            exsecutorSrc = inputs.exsecutor;
            reference = inputs.exsecutor.packages.${system}.somnium;
            # the module's default backend and cflags on this (AMD) platform
            fast = inputs.exsecutor.lib.buildExsecutorCProgram (inputs.exsecutor.lib.somniumCArgs // {
              cflags = [ "-march=x86-64-v3" "-mtune=znver4" ];
            });
            vexillumRef = import ./modules/screensaver/vexillum.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "reference";
            };
            vexillumFast = import ./modules/screensaver/vexillum.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "c";
              cflags = [ "-march=x86-64-v3" "-mtune=znver4" ];
            };
            wygzantivmRef = import ./modules/screensaver/wygzantivm.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "reference";
            };
            wygzantivmFast = import ./modules/screensaver/wygzantivm.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "c";
              cflags = [ "-march=x86-64-v3" "-mtune=znver4" ];
            };
            command = pkgs.callPackage ./modules/screensaver/script.nix {
              somnium = fast;
              vexillum = vexillumFast;
              wygzantivm = wygzantivmFast;
            };
            cycling = pkgs.callPackage ./modules/screensaver/script.nix {
              somnium = fast;
              vexillum = vexillumFast;
              wygzantivm = wygzantivmFast;
              somnia = [ "pluvia" "abyssus" "vita" ];
              period = 1;
            };
            logo = pkgs.callPackage ./modules/screensaver/script.nix {
              somnium = fast;
              vexillum = vexillumFast;
              wygzantivm = wygzantivmFast;
              somnia = [ "signum" "plasma" ];
            };
            vexillumOnly = pkgs.callPackage ./modules/screensaver/script.nix {
              somnium = fast;
              vexillum = vexillumFast;
              wygzantivm = wygzantivmFast;
              somnia = [ "vexillum" ];
            };
            wygzantivmOnly = pkgs.callPackage ./modules/screensaver/script.nix {
              somnium = fast;
              vexillum = vexillumFast;
              wygzantivm = wygzantivmFast;
              somnia = [ "wygzantivm" ];
            };
          in
          pkgs.runCommand "screensaver-tests"
            {
              nativeBuildInputs = [ pkgs.coreutils pkgs.diffutils pkgs.gnugrep ];
              meta = with nixpkgs.lib; {
                description = "Assert both Exsecutor screensaver builds render their golden frames and the viewer pipeline decodes and exits";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out work
              cd work
              export HOME="$PWD"
              E=${exsecutorSrc}
              fail=0
              pass() { echo "PASS  $*"; }
              no() { echo "FAIL  $*" >&2; fail=1; }

              # ── 1. both engines against exsecutor's goldens ─────────────
              for build in reference:${reference} c:${fast}; do
                name=''${build%%:*}
                bin=''${build#*:}/bin/somnium
                found=0
                for n in plasma ignis vita semen_nihil pluvia stellae cuniculus abyssus titulus titulus_volatus signum fulmen cruor pyramis edictum; do
                  found=$((found + 1))
                  if "$bin" < "$E/tests/data/somnium_$n.bin" > "$name.$n.out" \
                      && cmp -s "$name.$n.out" "$E/tests/programs/somnium_$n/expected.out"; then
                    pass "$name somnium $n: identical to the oracle"
                  else
                    no "$name somnium $n: differs from exsecutor's tests/programs/somnium_$n/expected.out"
                  fi
                done
                for n in ignotum brevis longa magia signum_brevis signum_magia; do
                  found=$((found + 1))
                  rc=0
                  "$bin" < "$E/tests/data/somnium_$n.bin" > "$name.$n.out" || rc=$?
                  if [ "$rc" -eq 1 ] && [ ! -s "$name.$n.out" ]; then
                    pass "$name somnium refuses $n: exit 1, nothing written"
                  else
                    no "$name somnium $n: exit $rc and $(stat -c %s "$name.$n.out") bytes, expected exit 1 and none"
                  fi
                done
                # A renamed fixture directory must not turn part 1 into a no-op.
                [ "$found" -eq 21 ] || no "$name: part 1 inspected $found fixtures, expected 21"
              done

              # ── 2. the host encoder against exsecutor's requests ────────
              while read -r n id skip write seed; do
                if ${command}/bin/oligarchy-screensaver --request "$id" "$skip" "$write" "$seed" \
                    | cmp -s - <(head -c 17 "$E/tests/data/somnium_$n.bin"); then
                  pass "request $n: identical to exsecutor's tests/data/somnium_$n.bin"
                else
                  no "request $n: the encoder in script.nix disagrees with exsecutor's fixture"
                fi
              done <<'EOF'
              plasma 0 37 2 0x0BADCAFE
              ignis 1 60 1 1
              vita 2 23 2 0x5EED
              semen_nihil 0 0 1 0
              pluvia 3 40 1 0x51
              abyssus 6 300 1 0x54
              signum 8 20 1 0x56
              ignotum 13 0 1 1
              EOF
              if cmp -s <(tail -c 44801 "$E/tests/data/somnium_signum.bin") \
                  ${fast}/share/somnium/signaculum_mesh.bin; then
                pass "the shipped 3D model is exsecutor's tests/data/signaculum_mesh.bin"
              else
                no "share/somnium/signaculum_mesh.bin is not the model the goldens were rendered from"
              fi

              # ── 2b. vexillum (in-tree Exsecutor banner): parity + refusals ─
              ${command}/bin/oligarchy-screensaver --request 13 0 30 7 > vex.req
              ${vexillumRef}/bin/vexillum < vex.req > vex.ref.out
              ${vexillumFast}/bin/vexillum < vex.req > vex.c.out
              if [ "$(stat -c %s vex.c.out)" -eq 1440000 ] && cmp -s vex.ref.out vex.c.out; then
                pass "vexillum: reference and c builds render 30 identical 160x100 rgb24 frames"
              else
                no "vexillum: reference and c builds differ or wrong size"
              fi
              for build in reference:${vexillumRef} c:${vexillumFast}; do
                name=''${build%%:*}; bin=''${build#*:}/bin/vexillum
                for bad in brevis longa magia; do
                  rc=0
                  "$bin" < "$E/tests/data/somnium_$bad.bin" > "$name.vex.$bad.out" || rc=$?
                  if [ "$rc" -eq 1 ] && [ ! -s "$name.vex.$bad.out" ]; then
                    pass "$name vexillum refuses $bad: exit 1, nothing written"
                  else
                    no "$name vexillum $bad: exit $rc, expected exit 1 and 0 bytes"
                  fi
                done
                ${command}/bin/oligarchy-screensaver --request 12 0 1 7 > vex.wrongid.req
                rc=0
                "$bin" < vex.wrongid.req > "$name.vex.wrongid.out" || rc=$?
                if [ "$rc" -eq 1 ] && [ ! -s "$name.vex.wrongid.out" ]; then
                  pass "$name vexillum refuses wrong effect id 12: exit 1, nothing written"
                else
                  no "$name vexillum wrongid: exit $rc, expected exit 1 and 0 bytes"
                fi
              done

              # ── 2c. wygzantivm (in-tree Exsecutor waving flag): parity + refusals ─
              ${command}/bin/oligarchy-screensaver --request 14 0 30 7 > wyg.req
              ${wygzantivmRef}/bin/wygzantivm < wyg.req > wyg.ref.out
              ${wygzantivmFast}/bin/wygzantivm < wyg.req > wyg.c.out
              if [ "$(stat -c %s wyg.c.out)" -eq 1440000 ] && cmp -s wyg.ref.out wyg.c.out; then
                pass "wygzantivm: reference and c builds render 30 identical 160x100 rgb24 frames"
              else
                no "wygzantivm: reference and c builds differ or wrong size"
              fi
              for build in reference:${wygzantivmRef} c:${wygzantivmFast}; do
                name=''${build%%:*}; bin=''${build#*:}/bin/wygzantivm
                for bad in brevis longa magia; do
                  rc=0
                  "$bin" < "$E/tests/data/somnium_$bad.bin" > "$name.wyg.$bad.out" || rc=$?
                  if [ "$rc" -eq 1 ] && [ ! -s "$name.wyg.$bad.out" ]; then
                    pass "$name wygzantivm refuses $bad: exit 1, nothing written"
                  else
                    no "$name wygzantivm $bad: exit $rc, expected exit 1 and 0 bytes"
                  fi
                done
                ${command}/bin/oligarchy-screensaver --request 13 0 1 7 > wyg.wrongid.req
                rc=0
                "$bin" < wyg.wrongid.req > "$name.wyg.wrongid.out" || rc=$?
                if [ "$rc" -eq 1 ] && [ ! -s "$name.wyg.wrongid.out" ]; then
                  pass "$name wygzantivm refuses wrong effect id 13: exit 1, nothing written"
                else
                  no "$name wygzantivm wrongid: exit $rc, expected exit 1 and 0 bytes"
                fi
              done

              # ── 3. the real pipeline, headless ──────────────────────────
              for run in "cycling:${cycling}:45" "logo:${logo}:30" "vexillum:${vexillumOnly}:30" "wygzantivm:${wygzantivmOnly}:30"; do
                label=''${run%%:*}; rest=''${run#*:}
                cmd=''${rest%:*}; n=''${rest##*:}
                rc=0
                timeout 300 "$cmd/bin/oligarchy-screensaver" --headless "$n" "$label.log" || rc=$?
                if [ "$rc" -eq 0 ]; then
                  pass "$label: oligarchy-screensaver --headless $n exited 0 when mpv did"
                elif [ "$rc" -eq 124 ]; then
                  no "$label: oligarchy-screensaver did not exit after mpv quit (timeout): the producer loop is spinning"
                else
                  no "$label: oligarchy-screensaver --headless exited $rc"
                  tail -n 40 "$label.log" >&2 || true
                fi
                if grep -qF 'VO: [null] 160x100 rgb24' "$label.log"; then
                  pass "$label: mpv decoded the stream as 160x100 rgb24"
                else
                  no "$label: mpv's log has no 'VO: [null] 160x100 rgb24' line"
                  tail -n 40 "$label.log" >&2 || true
                fi
              done

              # ── 4. the idle-inhibit trap + presentation path ────────────
              # vo=null in --headless overrides --vo=gpu; the live argv must
              # still contain --vo=gpu so a Wayland session does not get
              # mpv's default gpu-next (Vulkan, may pick the dGPU).
              SCRIPT=${command}/bin/oligarchy-screensaver
              for flag in \
                  '--stop-screensaver=no' \
                  '--vo=gpu' \
                  '--gpu-api=opengl' \
                  '--hwdec=no' \
                  '--ao=null' \
                  '--video-sync=display-resample' \
                  '--scale=nearest' \
                  '--cscale=nearest' \
                  '--dscale=nearest'
              do
                if grep -qF -- "$flag" "$SCRIPT"; then
                  pass "viewer argv has $flag"
                else
                  no "$flag is missing from oligarchy-screensaver"
                fi
              done

              # ── measurement, not assertion ──────────────────────────────
              for build in reference:${reference} c:${fast}; do
                name=''${build%%:*}
                bin=''${build#*:}/bin/somnium
                for s in 0:plasma 1:ignis 2:vita 3:pluvia 4:stellae 5:cuniculus 6:abyssus 7:titulus 8:signum 9:fulmen 10:cruor 11:pyramis 12:edictum; do
                  id=''${s%%:*}; eff=''${s#*:}
                  if [ "$id" -eq 8 ]; then
                    { ${command}/bin/oligarchy-screensaver --request "$id" 0 60 7; cat ${fast}/share/somnium/signaculum_mesh.bin; } > req.bin
                  else
                    ${command}/bin/oligarchy-screensaver --request "$id" 0 60 7 > req.bin
                  fi
                  t0=$(date +%s%N)
                  "$bin" < req.bin > /dev/null
                  t1=$(date +%s%N)
                  ms=$(( (t1 - t0) / 1000000 ))
                  [ "$ms" -gt 0 ] || ms=1
                  echo "measured: $name $eff: 60 frames in $ms ms = $(( 60000 / ms )) fps" | tee -a $out/report.txt
                done
              done

              for build in reference:${vexillumRef} c:${vexillumFast}; do
                name=''${build%%:*}; bin=''${build#*:}/bin/vexillum
                ${command}/bin/oligarchy-screensaver --request 13 0 60 7 > req.bin
                t0=$(date +%s%N)
                "$bin" < req.bin > /dev/null
                t1=$(date +%s%N)
                ms=$(( (t1 - t0) / 1000000 ))
                [ "$ms" -gt 0 ] || ms=1
                echo "measured: $name vexillum: 60 frames in $ms ms = $(( 60000 / ms )) fps" | tee -a $out/report.txt
              done

              for build in reference:${wygzantivmRef} c:${wygzantivmFast}; do
                name=''${build%%:*}; bin=''${build#*:}/bin/wygzantivm
                ${command}/bin/oligarchy-screensaver --request 14 0 60 7 > req.bin
                t0=$(date +%s%N)
                "$bin" < req.bin > /dev/null
                t1=$(date +%s%N)
                ms=$(( (t1 - t0) / 1000000 ))
                [ "$ms" -gt 0 ] || ms=1
                echo "measured: $name wygzantivm: 60 frames in $ms ms = $(( 60000 / ms )) fps" | tee -a $out/report.txt
              done

              [ "$fail" -eq 0 ] || { echo "screensaver-tests: FAILED" >&2; exit 1; }
              echo "screensaver-tests: both engines, encoder, viewer pipeline and idle flag all pass" \
                >> $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # hypr-session restore fixtures.
        #
        # `hypr-session restore` relaunches the windows from the last saved
        # session, which means it builds a `hyprctl dispatch exec` line per
        # entry out of /proc-derived argv. The quoting in those lines is the
        # whole correctness story and it cannot be exercised live in a sandbox
        # (no compositor), so `--dry-run` prints them and this gate diffs them
        # against checked-in expectations. Bash and jq only: no KVM, no X, no
        # compositor.
        #
        # Run on demand:  nix build .#hypr-session-tests
        # ════════════════════════════════════════════════════════════════════
        hypr-session-tests =
          let
            script = ./home/scripts/hypr-session.sh;
            fixtures = ./home/scripts/testdata/hypr-session;
          in
          pkgs.runCommand "hypr-session-tests"
            {
              nativeBuildInputs = [ pkgs.bash pkgs.jq pkgs.coreutils ];
              meta = with nixpkgs.lib; {
                description = "Assert hypr-session restore --dry-run matches its fixtures";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out work
              cd work
              # The script defaults its session file under $HOME; give it one
              # that exists so a --from-less code path can never write to /.
              export HOME="$PWD"

              found=0
              fail=0
              for fixture in ${fixtures}/*.json; do
                [ -e "$fixture" ] || continue
                name=$(basename "$fixture" .json)
                expected="${fixtures}/$name.expected"
                found=$((found+1))

                if [ ! -e "$expected" ]; then
                  echo "FAIL  $name — no $name.expected beside the fixture" >&2
                  fail=1
                  continue
                fi

                if ! bash ${script} restore --dry-run --from "$fixture" > "$name.actual" 2> "$name.err"; then
                  echo "FAIL  $name — restore --dry-run exited non-zero:" >&2
                  cat "$name.err" >&2
                  fail=1
                  continue
                fi

                if diff -u "$expected" "$name.actual"; then
                  echo "PASS  $name"
                else
                  echo "FAIL  $name — dry-run output differs from $name.expected" >&2
                  fail=1
                fi
              done

              # Inspected nothing is a FAIL: a renamed fixture directory must
              # not quietly turn this gate into a no-op.
              if [ "$found" -eq 0 ]; then
                echo "hypr-session-tests: no *.json fixtures found; inspected nothing" >&2
                exit 1
              fi

              [ "$fail" -eq 0 ] || exit 1
              echo "$found hypr-session restore fixture(s) match their expected dry-run output" \
                > $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # Captive portal scripts — modules/captive-portal/tests/run.sh.
        #
        # The watcher, captive-login and nmtui-portal are plain bash files
        # configured through CAPTIVE_* env vars precisely so this gate can run
        # the SAME files against a fake nmcli: the open-once-per-episode state
        # machine, the re-arm on full/none, the display-vs-TTY split and the
        # nmtui hand-off are all asserted here without a VM. What only a
        # booted NetworkManager can prove (that the probe actually flips to
        # PORTAL) lives in tests/default.nix as .#test-captive-portal.
        #
        # Run on demand:  nix build .#captive-portal-tests
        # ════════════════════════════════════════════════════════════════════
        captive-portal-tests =
          pkgs.runCommand "captive-portal-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.shellcheck
                pkgs.coreutils
                pkgs.findutils
                pkgs.gnugrep
                pkgs.gnused
                pkgs.util-linux
                pkgs.jq
                pkgs.openssh
                pkgs.python3
              ];
              meta = with nixpkgs.lib; {
                description = "Assert the captive-portal scripts and the portal-VM orchestrator against fakes; bash, no KVM";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              cp -r ${./modules/captive-portal} src
              chmod -R u+w src
              # The sandbox has no /usr/bin/env; the shebangs must resolve.
              patchShebangs src/bin src/tests

              find src/bin src/tests -type f -print0 | xargs -0 shellcheck
              echo "shellcheck: clean" | tee $out/report.txt

              bash src/tests/run.sh 2>&1 | tee -a $out/report.txt
              test "''${PIPESTATUS[0]}" -eq 0

              # The portal-VM orchestrator (Design F): real jq, sha256sum and
              # ssh-keygen; fakes for everything that needs root or hardware.
              bash src/tests/vm-run.sh 2>&1 | tee -a $out/report.txt
              test "''${PIPESTATUS[0]}" -eq 0
            '';

        # ════════════════════════════════════════════════════════════════════
        # oligarchy-adopt fixtures — docs/localization-roadmap.md §8.
        #
        # The adoption tool reads the /etc a stock install left behind and
        # writes custom.locale.* into ~/.config/oligarchy/local.nix. Both
        # halves are testable without a VM: the fixtures are fake filesystem
        # roots, and the assertion is an exact diff of the Nix it emits.
        #
        # A fixture carrying `existing-local.nix` is the merge case — the tool
        # must not clobber a file the user already has (the control centre's
        # wholesale overwrite of state.nix is the failure this avoids) — so it
        # is run with --out against a COPY and the resulting file is diffed,
        # not stdout.
        #
        # Run on demand:  nix build .#locale-adopt-fixtures
        # ════════════════════════════════════════════════════════════════════
        locale-adopt-fixtures =
          let
            fixtures = ./modules/locale/tests/fixtures;
          in
          pkgs.runCommand "locale-adopt-fixtures"
            {
              nativeBuildInputs = [ oligarchyAdopt pkgs.coreutils pkgs.diffutils ];
              meta = with nixpkgs.lib; {
                description = "Assert oligarchy-adopt turns fixture /etc trees into the expected custom.locale.*";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out work
              cd work
              # The tool defaults --out under $HOME; give it one that exists so
              # no code path can ever write to /.
              export HOME="$PWD"

              found=0
              fail=0
              for case in ${fixtures}/*/; do
                [ -d "$case" ] || continue
                name=$(basename "$case")
                expected="$case/expected.nix"
                found=$((found+1))

                if [ ! -e "$expected" ]; then
                  echo "FAIL  $name — no expected.nix beside the fixture" >&2
                  fail=1
                  continue
                fi

                if [ -e "$case/expect-exit-2" ]; then
                  # Refusal case: the tool must exit 2, write NOTHING (the
                  # file is byte-identical to existing-local.nix) and leave no
                  # backup behind. `if !` keeps the intended non-zero exit
                  # from aborting the loop under the builder's set -e.
                  cp "$case/existing-local.nix" "$name.local.nix"
                  chmod u+w "$name.local.nix"
                  rc=0
                  oligarchy-adopt --root "$case" --out "$name.local.nix" > "$name.log" 2>&1 || rc=$?
                  if [ "$rc" -ne 2 ]; then
                    echo "FAIL  $name — expected exit 2 (refusal), got $rc:" >&2
                    cat "$name.log" >&2
                    fail=1
                    continue
                  fi
                  if [ -e "$name.local.nix.bak-adopt" ]; then
                    echo "FAIL  $name — a backup was written despite the refusal" >&2
                    fail=1
                    continue
                  fi
                  if diff -u "$expected" "$name.local.nix"; then
                    echo "PASS  $name (refused, file untouched)"
                  else
                    echo "FAIL  $name — --out was modified despite the refusal" >&2
                    fail=1
                  fi
                  continue
                fi

                if [ -e "$case/existing-local.nix" ]; then
                  # Merge case: run against a writable copy and diff the RESULT.
                  cp "$case/existing-local.nix" "$name.local.nix"
                  chmod u+w "$name.local.nix"
                  if ! oligarchy-adopt --root "$case" --out "$name.local.nix" > "$name.log" 2>&1; then
                    echo "FAIL  $name — oligarchy-adopt exited non-zero:" >&2
                    cat "$name.log" >&2
                    fail=1
                    continue
                  fi
                  actual="$name.local.nix"
                else
                  if ! oligarchy-adopt --root "$case" --stdout > "$name.actual" 2> "$name.err"; then
                    echo "FAIL  $name — oligarchy-adopt --stdout exited non-zero:" >&2
                    cat "$name.err" >&2
                    fail=1
                    continue
                  fi
                  actual="$name.actual"
                fi

                if diff -u "$expected" "$actual"; then
                  echo "PASS  $name"
                else
                  echo "FAIL  $name — emitted Nix differs from expected.nix" >&2
                  fail=1
                fi
              done

              # Inspected nothing is a FAIL: a renamed fixture directory must
              # not quietly turn this gate into a no-op.
              if [ "$found" -eq 0 ]; then
                echo "locale-adopt-fixtures: no fixture directories found; inspected nothing" >&2
                exit 1
              fi

              [ "$fail" -eq 0 ] || exit 1
              echo "$found oligarchy-adopt fixture(s) emit exactly their expected.nix" > $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # Slackware / Monarchy export: Oligarchy applications as .txz packages.
        #
        # lib/mkSlackwareTxz.nix packs files into a Slackware package and
        # refuses to finish if install/slack-desc is malformed or any file
        # references /nix/store. The two Exsecutor screensavers are exported
        # from their C-backend build, recompiled statically against musl
        # (lib/mkStaticExsecutorCProgram.nix), so the package runs on a
        # system with no Nix. docs/slackware-export.md describes the pipeline.
        #
        #   nix build .#vexillum-txz .#wygzantivm-txz
        # ════════════════════════════════════════════════════════════════════
        vexillum-txz =
          let
            mkSlackwareTxz = import ./lib/mkSlackwareTxz.nix { inherit pkgs; };
            mkStatic = import ./lib/mkStaticExsecutorCProgram.nix { inherit pkgs; };
            cBuild = import ./modules/screensaver/vexillum.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "c";
            };
            static = mkStatic {
              cProgram = cBuild;
              host = "${inputs.exsecutor}/examples/somnium/hospes.c";
            };
          in
          mkSlackwareTxz {
            pname = "vexillum";
            version = "0.1.0";
            entries = [
              {
                source = "${static}/bin/vexillum";
                dest = "usr/bin/vexillum";
                mode = "0755";
              }
              {
                source = ./modules/screensaver/slackware/vexillum-play;
                dest = "usr/bin/vexillum-play";
                mode = "0755";
              }
            ];
            docs = [ ./modules/screensaver/slackware/vexillum/README ];
            slackDesc = [
              "vexillum (animated heraldic Exsecutor screensaver)"
              ""
              "vexillum renders the animated DEVS MEVS / MISERERE NOBIS banner."
              "It is written in Exsecutor and reads one 17-byte SOM1 request on"
              "stdin, then writes 160x100 rgb24 frames (48000 bytes each) to"
              "stdout. vexillum-play shows it fullscreen through mpv."
              ""
              "Statically linked against musl: no libc and no Nix needed."
              ""
              "Homepage: https://github.com/ALH477/Oligarchy"
              ""
            ];
          };

        wygzantivm-txz =
          let
            mkSlackwareTxz = import ./lib/mkSlackwareTxz.nix { inherit pkgs; };
            mkStatic = import ./lib/mkStaticExsecutorCProgram.nix { inherit pkgs; };
            cBuild = import ./modules/screensaver/wygzantivm.nix {
              inherit pkgs;
              exsecutor = inputs.exsecutor;
              backend = "c";
            };
            static = mkStatic {
              cProgram = cBuild;
              host = "${inputs.exsecutor}/examples/somnium/hospes.c";
            };
          in
          mkSlackwareTxz {
            pname = "wygzantivm";
            version = "0.1.0";
            entries = [
              {
                source = "${static}/bin/wygzantivm";
                dest = "usr/bin/wygzantivm";
                mode = "0755";
              }
              {
                source = ./modules/screensaver/slackware/wygzantivm-play;
                dest = "usr/bin/wygzantivm-play";
                mode = "0755";
              }
            ];
            docs = [ ./modules/screensaver/slackware/wygzantivm/README ];
            slackDesc = [
              "wygzantivm (waving flag Exsecutor screensaver)"
              ""
              "wygzantivm renders the waving imperial-purple Wygzantivm flag"
              "with FOR WYGZANTIVM! rolling across it. It is written in"
              "Exsecutor and reads one 17-byte SOM1 request on stdin, then"
              "writes 160x100 rgb24 frames (48000 bytes each) to stdout."
              "wygzantivm-play shows it fullscreen through mpv."
              ""
              "Statically linked against musl: no libc and no Nix needed."
              ""
              "Homepage: https://github.com/ALH477/Oligarchy"
            ];
          };
      }
      # ══════════════════════════════════════════════════════════════════════
      # The tests/default.nix VM suite, surfaced as `packages.test-<name>`.
      #
      # These are `pkgs.testers.runNixOSTest` and therefore need KVM. They go
      # in `packages`, NOT in `checks`, and that placement is deliberate:
      # `checks.${system}` is currently KVM-free (it builds the system
      # toplevel and nothing else), which is what lets a runner without
      # /dev/kvm still run `nix flake check`. Folding five VM tests into
      # `checks` would silently take that property away.
      #
      # Same reasoning as the plugins-*/p2p-* gates above, which are also
      # packages rather than checks. CI runs them by name on the self-hosted
      # builder — see .github/workflows/gates.yml.
      # ══════════════════════════════════════════════════════════════════════
      // (
        let
          vmTests = import ./tests {
            inherit pkgs hydramesh;
            inherit (nixpkgs) lib;
            # The portal-VM tests build a guest with microvm.nix's guest module.
            microvm = oligarchy-plugins.inputs.microvm;
          };
        in
        nixpkgs.lib.mapAttrs'
          (name: drv: nixpkgs.lib.nameValuePair "test-${name}" drv)
          vmTests
      );

      # ════════════════════════════════════════════════════════════════════════
      # Locale contract gate — docs/localization-roadmap.md §8.
      #
      # `legacyPackages`, NOT `packages`, and that placement is the whole
      # reason this file has a legacyPackages output at all.
      #
      # The payload below is a `pkgs.writeText` with 25 complete NixOS + Home
      # Manager evaluations interpolated into it, so it is forced as soon as
      # anything computes this derivation's `drvPath` — building is not
      # required. `nix flake check` forces `drvPath` of every `packages.*`
      # entry (that is how it reports "package X does not evaluate"), so
      # living in `packages` would have put 25 full system evals on the
      # critical path of every `nix flake check` — i.e. every push to main via
      # gates.yml, the `flake_check` MCP tool's 900 s budget, and the
      # validation command in CLAUDE.md. "Run on demand" would have been false.
      #
      # `nix flake check` checks the SYSTEM names under `legacyPackages` and
      # deliberately does not recurse into the values, so from here the 25
      # evals happen only when someone actually asks for this gate.
      # `nix build .#locale-contract` still resolves: the default attr-path
      # search tries `packages.<system>.<name>` and then
      # `legacyPackages.<system>.<name>`, so the invocation is unchanged.
      #
      # Contrast `session-survives-switch`, which stays in `packages`: it does
      # ONE evaluation of one host and costs roughly what `nix flake check`
      # was already paying.
      #
      # ── what it asserts ──────────────────────────────────────────────────
      # Evaluates every nixosConfiguration under five languages and asserts
      # the things that are silent when they break. Pure eval: no KVM, no
      # closure — but it does evaluate 25 complete system configs (Home
      # Manager included), so it is minutes, not seconds.
      #
      # The line this gate exists for is the MIRROR: services.xserver.xkb
      # (X11/XWayland), Hyprland's input.kb_layout (Wayland) and the console
      # keymap (the TTY and the LUKS prompt) are three different consumers of
      # one keyboard description, and they used to be three independent
      # literals. Nothing at runtime complains when they disagree — you find
      # out at the LUKS prompt, in the dark, typing a passphrase on a layout
      # nobody chose. So: they are all derived from custom.locale.keyboard.*,
      # and this asserts the derivation still holds on every host.
      #
      # Anti-vacuity, per mcp_self_audit's two rules: a combination that was
      # not inspected is a SKIP that is REPORTED and counts against the
      # required 25, and the mirror check itself must have run at least once
      # (a Home-Manager-less host would otherwise let the most valuable
      # assertion in the file pass having compared nothing).
      #
      # Run on demand:  nix build .#locale-contract
      # ════════════════════════════════════════════════════════════════════════
      packages."aarch64-linux" = {
        iso = nixos-generators.nixosGenerate {
          system = "aarch64-linux";
          format = "install-iso";
          specialArgs = builtins.removeAttrs specialArgs [ "archibaldos" ];
          modules = asahiIsoModules;
        };

        default = self.packages."aarch64-linux".iso;
      };

      legacyPackages.${system} = {
        # installer-contract — what the installer writes becomes the target
        # the user picked, under THEIR identity: host name, account, locale in
        # custom.locale.*, boot loader, LUKS, autologin; none of the
        # maintainer's SSH keys and not his git identity. Three complete
        # system evaluations (Home Manager included), hence legacyPackages for
        # the reason given at locale-contract below: `nix flake check` never
        # pays for it.  nix build .#installer-contract
        installer-contract = import ./tests/installer/contract.nix { inherit pkgs mkInstalled; };

        # onboarding-contract — oligarchy-new-host and oligarchy-doctor, plus
        # evaluation of a generated host with local.nix overrides.
        #   nix build .#onboarding-contract
        onboarding-contract = import ./tests/onboarding/contract.nix { inherit pkgs mkInstalled; };

        # platform-contract — nixos-generic stays hardware-neutral and the
        # five existing targets keep their framework / gpu / cpu profile.
        # Six host evaluations, eval-only, hence legacyPackages.
        #   nix build .#platform-contract
        # demod-contract — first-class DeMoD integration, DSP VM portability,
        # and DCF control-center hygiene (eval-only).
        #   nix build .#demod-contract
        demod-contract = import ./tests/demod/contract.nix {
          inherit pkgs mkInstalled;
          hosts = self.nixosConfigurations;
        };

        # asahi-contract — Apple Silicon / Asahi Linux (aarch64-linux) host and
        # ARM64 live installer ISO evaluation contract (eval-only).
        #   nix build .#asahi-contract
        asahi-contract = import ./tests/asahi/contract.nix {
          inherit pkgs;
          host = self.nixosConfigurations.nixos-asahi;
          iso = (nixpkgs.lib.nixosSystem {
            system = "aarch64-linux";
            specialArgs = builtins.removeAttrs specialArgs [ "archibaldos" ];
            modules = asahiIsoModules ++ [ nixos-generators.nixosModules.install-iso ];
          }).config;
          isoDrvPath = self.packages."aarch64-linux".iso.drvPath;
          installerProfiles = asahiInstallerProfiles;
        };

        # cpu-firmware-hardening-contract — opt-in CPU firmware controls.
        #   nix build .#cpu-firmware-hardening-contract
        cpu-firmware-hardening-contract = import ./tests/cpu-firmware-hardening/contract.nix {
          inherit pkgs nixpkgs;
          hosts = self.nixosConfigurations;
        };

        platform-contract = import ./tests/platform/contract.nix {
          inherit pkgs nixpkgs;
          hosts = self.nixosConfigurations;
          # The live ISO, evaluated exactly as nixos-generators' nixosGenerate
          # does it (same modules, same specialArgs, plus the install-iso
          # format module), because the image derivation does not expose its
          # config.
          iso = (nixpkgs.lib.nixosSystem {
            inherit system;
            specialArgs = builtins.removeAttrs specialArgs [ "archibaldos" ];
            modules = isoModules ++ [ nixos-generators.nixosModules.install-iso ];
          }).config;
          nixosModule = self.nixosModules.default;
        };

        # dsp-route-contract — the DSP VM on .#nixos with custom.companions:
        # the routed tap, forwarding scoped to the guest (and nft accepting
        # the table), this host's NetJack2 unit, and the guest built from this
        # host running JACK, the NetJack2 manager, the DeMoD engine and its
        # bridges on the host's addresses. One host evaluation plus the guest.
        #   nix build .#dsp-route-contract
        dsp-route-contract =
          let
            host = self.nixosConfigurations.nixos.extendModules {
              modules = [{ custom.vm.dsp.enable = true; custom.companions.enable = true; }];
            };
          in
          import ./tests/dsp-vm/contract.nix {
            inherit pkgs host;
            # Evaluated with the image format's own module, as mkDspImage
            # builds it (that is where the guest's file systems come from).
            guest = nixpkgs.lib.nixosSystem {
              inherit system;
              modules = dspGuestModules ++ [
                nixos-generators.nixosModules.qcow-efi
                { oligarchy.dspGuest = dspGuestFor host.config; }
              ];
            };
          };

        locale-contract =
          let
            lib' = nixpkgs.lib;

            hosts = [ "nixos" "nixos-fw13" "nixos-intel" "nixos-optimus" "builder" ];

            # en-US is the maintainer's machine and must stay a no-op; de-DE
            # is a Latin layout change; ja-JP is CJK fonts + an input method;
            # ar-SA is RTL + a third script; xx-pseudo is the test locale the
            # module is required to warn about rather than reject.
            langs = [
              { l = "en-US"; tz = "America/Los_Angeles"; kb = "us"; }
              { l = "de-DE"; tz = "Europe/Berlin"; kb = "de"; }
              { l = "ja-JP"; tz = "Asia/Tokyo"; kb = "jp"; }
              { l = "ar-SA"; tz = "Asia/Riyadh"; kb = "ara"; }
              { l = "xx-pseudo"; tz = "UTC"; kb = "us"; }
            ];

            # The keymap name modules/locale.nix gives the ckbcomp derivation
            # it compiles from the SAME xkb description services.xserver.xkb
            # and Hyprland read. Every combination here leaves
            # custom.locale.keyboard.consoleKeyMap null, so every combination
            # must land on this derivation and not on a literal string (a
            # literal would mean the TTY/LUKS half stopped being derived).
            wantConsoleKeyMap = "xkb-console-keymap";

            inspect = host: lang:
              let
                cfg = (self.nixosConfigurations.${host}.extendModules {
                  modules = [{
                    # mkForce, not plain definitions. On any machine that has
                    # run `oligarchy-adopt`, ~/.config/oligarchy/local.nix
                    # sets these same three options at normal priority, and
                    # `nix build .#locale-contract --impure` would then throw
                    # "conflicting definitions" for all 25 rows at once. The
                    # gate is asking "given THIS language, does everything
                    # downstream agree?", which is exactly an override.
                    custom.locale.language = lib'.mkForce lang.l;
                    custom.locale.timeZone = lib'.mkForce lang.tz;
                    custom.locale.keyboard.layout = lib'.mkForce lang.kb;
                  }];
                }).config;

                # `a.b.c or null` returns null if ANY hop is missing, which is
                # what makes this safe on a host that carries no Hyprland (or
                # no Home Manager at all).
                hmUser = cfg.custom.user.name;
                hm = cfg.home-manager.users.${hmUser} or null;
                hyprKb = hm.wayland.windowManager.hyprland.settings.input.kb_layout or null;

                defaultLocale = cfg.i18n.defaultLocale;
                # supportedLocales entries carry a /CHARSET suffix that
                # defaultLocale does not; compare the locale half only.
                supported = cfg.i18n.supportedLocales or [ ];

                km = cfg.console.keyMap;

                fontNames = map (p: lib'.toLower (p.name or "")) cfg.fonts.packages;
              in
              {
                inherit host;
                language = lang.l;
                requestedTimeZone = lang.tz;
                requestedLayout = lang.kb;
                # Forced explicitly: nothing else in a pure eval forces
                # assertions, and a gate that never evaluated one inspected
                # nothing. Warnings are recorded, not failed — §4.4 says
                # xx-pseudo and a fontless input method are warnings.
                failedAssertions = map (a: a.message) (lib'.filter (a: !a.assertion) cfg.assertions);
                warnings = cfg.warnings;
                inherit defaultLocale;
                # Near-tautological on 25.11, where i18n.supportedLocales is
                # itself derived from i18n.defaultLocale — kept because it
                # costs nothing and stops being tautological the moment any
                # host or profile sets supportedLocales by hand, which is the
                # case where glibc silently generates no locale and falls
                # back to C.
                defaultLocaleSupported =
                  lib'.any (e: builtins.head (lib'.splitString "/" e) == defaultLocale) supported;
                timeZone = cfg.time.timeZone;
                xkbLayout = cfg.services.xserver.xkb.layout;
                # Recorded as a NAME, never as the derivation itself: the row
                # is serialised to JSON, and the point of comparison is which
                # keymap was chosen, not its store path.
                consoleKeyMap =
                  if km == null then "<null>"
                  else if lib'.isDerivation km then (km.name or "<unnamed derivation>")
                  else toString km;
                # Informational. modules/locale.nix keeps this FALSE and sets
                # console.keyMap to the compiled derivation instead, so this
                # is reported for the reviewer rather than asserted.
                consoleUseXkbConfig = cfg.console.useXkbConfig;
                hmPresent = hm != null;
                hyprKbLayout = hyprKb;
                cjkFont = lib'.any (n: lib'.hasInfix "cjk" n) fontNames;
                notoFont = lib'.any (n: lib'.hasInfix "noto" n) fontNames;
              };

            # Every recorded field is tryEval'd on its OWN, rather than the
            # row as a whole, so a combination that fails to evaluate reports
            # WHICH attributes died instead of an opaque "evaluation failed".
            # builtins.tryEval cannot hand back the message, so naming the
            # attributes is the most a pure eval can say — but it is enough to
            # reproduce by hand, and it distinguishes "this host has no
            # Hyprland" from "the whole module system blew up".
            #
            # The override fields above are deliberately NOT inside this net:
            # they are mkForce, so a local.nix conflict cannot reach here at
            # all, and if one ever did the right outcome is a hard error
            # naming the option, not 25 identical SKIPs.
            probe = host: lang:
              let
                tried = lib'.mapAttrs
                  (_: v: builtins.tryEval (builtins.deepSeq v v))
                  (inspect host lang);
                broken = lib'.attrNames (lib'.filterAttrs (_: r: !r.success) tried);
              in
              if broken == [ ] then
                (lib'.mapAttrs (_: r: r.value) tried) // { skipped = false; }
              else {
                inherit host;
                language = lang.l;
                requestedTimeZone = lang.tz;
                requestedLayout = lang.kb;
                skipped = true;
                reason = "could not evaluate: ${lib'.concatStringsSep ", " broken}";
              };

            payload = pkgs.writeText "locale-contract.json"
              (builtins.toJSON {
                rows = lib'.concatMap (h: map (l: probe h l) langs) hosts;
              });
          in
          pkgs.runCommand "locale-contract"
            {
              nativeBuildInputs = [ pkgs.jq ];
              TZDATA = pkgs.tzdata;
              WANT_CONSOLE_KEYMAP = wantConsoleKeyMap;
              meta = with nixpkgs.lib; {
                description = "Assert custom.locale.* drives xkb, Hyprland, console, fonts and tz on every host";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              rows=${payload}
              : > $out/report.txt

              total=$(jq '.rows | length' "$rows")
              if [ "$total" -ne 25 ]; then
                echo "locale-contract: $total combination(s) in the payload, expected 25 (5 hosts x 5 languages) — inspected nothing, or only part of the matrix" >&2
                exit 1
              fi

              fail=0
              mirrors=0

              while IFS= read -r row; do
                get() { printf '%s\n' "$row" | jq -r "$1"; }

                host=$(get '.host')
                lang=$(get '.language')
                want_tz=$(get '.requestedTimeZone')

                if [ "$(get '.skipped')" != "false" ]; then
                  echo "SKIP  $host/$lang — $(get '.reason // "unknown"')" | tee -a $out/report.txt >&2
                  fail=1
                  continue
                fi

                defloc=$(get '.defaultLocale')
                supported=$(get '.defaultLocaleSupported')
                tz=$(get '.timeZone')
                xkb=$(get '.xkbLayout')
                hypr=$(get '.hyprKbLayout // "<absent>"')
                keymap=$(get '.consoleKeyMap')
                usexkb=$(get '.consoleUseXkbConfig')
                cjk=$(get '.cjkFont')
                noto=$(get '.notoFont')
                nassert=$(get '.failedAssertions | length')
                nwarn=$(get '.warnings | length')

                echo "$host/$lang	tz=$tz	locale=$defloc	xkb=$xkb	hypr=$hypr	keymap=$keymap	useXkbConfig=$usexkb	cjk=$cjk	noto=$noto	assertions=$nassert	warnings=$nwarn" >> $out/report.txt

                bad=""

                if [ "$nassert" -ne 0 ]; then
                  bad="$bad; failing assertions: $(get '.failedAssertions | join(" | ")')"
                fi

                # Warnings are legitimate here (xx-pseudo is a test locale,
                # §4.4), so they are recorded rather than failed — but they go
                # in the report where a reviewer sees them.
                if [ "$nwarn" -ne 0 ]; then
                  get '.warnings[] | "        warning: \(.)"' >> $out/report.txt
                fi

                if [ "$supported" != "true" ]; then
                  bad="$bad; i18n.defaultLocale=$defloc is not in the derived i18n.supportedLocales (glibc will not generate it and falls back to C silently)"
                fi

                if [ "$tz" != "$want_tz" ]; then
                  bad="$bad; time.timeZone=$tz but custom.locale.timeZone asked for $want_tz"
                fi

                if [ ! -e "$TZDATA/share/zoneinfo/$tz" ]; then
                  bad="$bad; time.timeZone=$tz names no zone in tzdata"
                fi

                # The TTY/LUKS half of the mirror. Every combination here
                # leaves custom.locale.keyboard.consoleKeyMap null, so the
                # console keymap must be the derivation modules/locale.nix
                # COMPILES from the same xkb description — not a literal, and
                # not the unset "us" default. A string here means the TTY and
                # the LUKS prompt quietly stopped following the layout.
                if [ "$keymap" != "$WANT_CONSOLE_KEYMAP" ]; then
                  bad="$bad; console.keyMap=$keymap, expected the compiled $WANT_CONSOLE_KEYMAP — the TTY and the LUKS prompt are no longer derived from custom.locale.keyboard"
                fi

                # THE mirror assertion.
                if [ "$hypr" = "<absent>" ]; then
                  echo "        mirror not checked on $host/$lang (no Home Manager Hyprland config)" >> $out/report.txt
                else
                  mirrors=$((mirrors+1))
                  if [ "$xkb" != "$hypr" ]; then
                    bad="$bad; MIRROR: services.xserver.xkb.layout=$xkb but Hyprland input.kb_layout=$hypr — two literals again"
                  fi
                fi

                case "$lang" in
                  ja-JP)
                    [ "$cjk" = "true" ] || bad="$bad; ja-JP pulls no CJK font into fonts.packages (tofu everywhere, no error)"
                    ;;
                  ar-SA)
                    [ "$noto" = "true" ] || bad="$bad; ar-SA pulls no noto font into fonts.packages (no Arabic coverage)"
                    ;;
                esac

                if [ -n "$bad" ]; then
                  echo "FAIL  $host/$lang$bad" >&2
                  fail=1
                else
                  echo "PASS  $host/$lang"
                fi
              done < <(jq -c '.rows[]' "$rows")

              # The mirror is the reason this gate exists; if no combination
              # could check it, it passed having compared nothing.
              if [ "$mirrors" -eq 0 ]; then
                echo "locale-contract: the xkb/Hyprland mirror was never checked — no host exposed wayland.windowManager.hyprland.settings.input.kb_layout" >&2
                fail=1
              fi

              [ "$fail" -eq 0 ] || exit 1
              echo "inspected $total combination(s); mirror checked on $mirrors of them" >> $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════════
        # Captive portal contract — the things that are silent when they break.
        #
        # Same shape as locale-contract: pure eval of the real host config, no
        # KVM, no closure. Seven evaluations (base, https loginUrl, autoOpen
        # off, loginUrl with a port, and three microvm variants), so it sits in
        # legacyPackages beside locale-contract and never lands on
        # `nix flake check`'s critical path. .github/workflows/eval.yml runs it.
        #
        # What it asserts on nixosConfigurations.nixos:
        #   - the module is ENABLED there (a gate that inspected a disabled
        #     module inspected nothing)
        #   - NetworkManager's connectivity URI is exactly the probe the option
        #     describes and is plain http
        #   - the probe host and login host are on strictEgress.allow.domains,
        #     so enforcing egress can never make every portal read as "limited";
        #     the login host is the bare hostname even when loginUrl carries a
        #     port (modules/security/url-host.nix, shared with strict-egress)
        #   - the option is OFF by default; configuration.nix is what turns it on
        #   - the watcher unit exists, restarts always with no start-rate
        #     limit, and is wanted by the graphical session; the CLIs are on
        #     PATH; the browser kind is an isolated one; opens are rate-limited
        #   - an https loginUrl is REFUSED by the module's own assertion
        #   - autoOpen = false really removes the unit
        #
        # Run on demand:  nix build .#captive-portal-contract
        # ════════════════════════════════════════════════════════════════════════
        captive-portal-contract =
          let
            lib' = nixpkgs.lib;
            base = self.nixosConfigurations.nixos.config;
            override = m: (self.nixosConfigurations.nixos.extendModules { modules = [ m ]; }).config;
            withHttps = override { custom.network.captivePortal.loginUrl = lib'.mkForce "https://neverssl.com/"; };
            noAuto = override { custom.network.captivePortal.autoOpen = lib'.mkForce false; };
            # The defect this guards: loginHost used to be parsed with an
            # http://-only split that kept the port, so `portal.test:8080`
            # landed on strictEgress.allow.domains as a domain that never
            # resolves. The module now uses the same hostOf as strict-egress.
            withPort = override { custom.network.captivePortal.loginUrl = lib'.mkForce "http://portal.test:8080/"; };
            hostOf = import ./modules/security/url-host.nix { lib = lib'; };

            # Design F, as the shipped config would run it with kind = microvm.
            withVm = override { custom.network.captivePortal.browser.kind = lib'.mkForce "microvm"; };
            vmCfg = withVm.custom.network.captivePortal.microvm;
            g = vmCfg.build.guest.config;
            gStore = g.fileSystems."/nix/store" or { };
            vmSvc = withVm.systemd.services.captive-vm or null;
            viewer = withVm.systemd.services.captive-vm-viewer or null;
            dspCore = override {
              custom.network.captivePortal.browser.kind = lib'.mkForce "microvm";
              custom.network.captivePortal.microvm.cpu = lib'.mkForce 1;
              boot.kernelParams = [ "isolcpus=0,1" ];
            };
            storeKey = override {
              custom.network.captivePortal.browser.kind = lib'.mkForce "microvm";
              custom.network.captivePortal.microvm.publicKey = lib'.mkForce "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeFakeFakeFakeFakeFakeFakeFakeFakeFake";
              custom.network.captivePortal.microvm.signingKeyFile = lib'.mkForce "/nix/store/0000000000000000000000000000000-key";
            };
            failedWith = cfg: frag: lib'.any (a: !a.assertion && lib'.hasInfix frag a.message) cfg.assertions;

            cp = base.custom.network.captivePortal;
            conn = base.networking.networkmanager.settings.connectivity or { };
            loginHost = hostOf cp.loginUrl;
            egress = base.networking.firewall.strictEgress.allow.domains;
            pkgNames = map (p: p.name or "") base.environment.systemPackages;
            onPath = n: lib'.elem n pkgNames;
            svc = base.systemd.user.services.captive-portal-watch or null;

            payload = pkgs.writeText "captive-portal-contract.json" (builtins.toJSON {
              enabled = cp.enable;
              # Reads the option DECLARATION, so no extra eval: the module must
              # default off like every other feature, and `enabled` above then
              # proves it is configuration.nix that turns it on.
              defaultOff = !self.nixosConfigurations.nixos.options.custom.network.captivePortal.enable.default;
              uri = conn.uri or null;
              uriIsProbe = (conn.uri or "") == "http://${cp.probe.host}${cp.probe.path}";
              uriPlainHttp = lib'.hasPrefix "http://" (conn.uri or "");
              probeEnabled = conn.enabled or false;
              responseSet = (conn.response or "") != "";
              loginPlainHttp = lib'.hasPrefix "http://" cp.loginUrl;
              egressHasProbeHost = lib'.elem cp.probe.host egress;
              egressHasLoginHost = lib'.elem loginHost egress;
              hostStripsPort = hostOf "http://portal:8080/login" == "portal";
              hostStripsUserinfo = hostOf "http://u:p@portal/" == "portal";
              egressPortStripped =
                let d = withPort.networking.firewall.strictEgress.allow.domains;
                in lib'.elem "portal.test" d && !(lib'.any (lib'.hasInfix ":") d);
              cliOnPath = onPath "captive-login" && onPath "nmtui-portal" && onPath "captive-portal-watch";
              watcherPresent = svc != null;
              watcherRestartAlways = (svc.serviceConfig.Restart or null) == "always";
              watcherInSession = lib'.elem "graphical-session.target" (svc.wantedBy or [ ]);
              watcherNoStartLimit = (svc.unitConfig.StartLimitIntervalSec or null) == 0;
              # The audit's headline finding: the portal page never opens in
              # the everyday profile. kind = command is the VM gate's seam and
              # a deliberate choice elsewhere; xdg-open is the one that is not.
              browserIsolated = cp.browser.kind != "xdg-open";
              rateLimited = cp.minInterval >= 30;
              httpsRefused = lib'.any
                (a: !a.assertion && lib'.hasInfix "must be plain http://" a.message)
                withHttps.assertions;
              autoOpenOffRemovesUnit = !(noAuto.systemd.user.services ? captive-portal-watch);

              # ── Design F: the portal microVM ──
              # Off by default until its gates are green on the builder.
              vmOffByDefault = cp.browser.kind != "microvm" && !(base.systemd.services ? captive-vm);
              vmGuestModuleWired = vmCfg.guestModule != null;
              vmGuestStoreIsVerity = (gStore.device or "") == "/dev/mapper/nixstore" && (gStore.fsType or "") == "erofs";
              vmGuestVerityInInitrd = g.boot.initrd.systemd.dmVerity.enable && g.boot.initrd.systemd.services ? captive-verity;
              vmGuestNoWritableDisk = g.microvm.volumes == [ ] && g.microvm.shares == [ ] && g.microvm.writableStoreOverlay == null;
              vmGuestNoVsock = g.microvm.vsock.cid == null;
              vmGuestNoSsh = !g.services.openssh.enable;
              vmGuestNoNix = !g.nix.enable;
              vmGuestNoDocker = !(g.virtualisation.docker.enable or false);
              vmGuestNoLockdownClaim = !(lib'.any (p: lib'.hasPrefix "lockdown=" p) g.boot.kernelParams);
              vmOrchestratorNotify = (vmSvc.serviceConfig.Type or null) == "notify";
              vmOrchestratorBounded = !(lib'.elem "CAP_SYS_ADMIN" (vmSvc.serviceConfig.CapabilityBoundingSet or [ "CAP_SYS_ADMIN" ]));
              vmViewerOffline = (viewer.serviceConfig.PrivateNetwork or false) == true;
              vmViewerOwnVt = lib'.hasPrefix "/dev/tty" (viewer.serviceConfig.TTYPath or "");
              vmTapUnmanaged = lib'.elem "interface-name:cp0" withVm.networking.networkmanager.unmanaged;
              vmPolkitScoped = lib'.hasInfix "captive-vm.service" withVm.security.polkit.extraConfig;
              vmDspCoreRefused = failedWith dspCore "isolated (isolcpus)";
              vmStoreKeyRefused = failedWith storeKey "must not be a Nix store path";
            });
          in
          pkgs.runCommand "captive-portal-contract"
            {
              nativeBuildInputs = [ pkgs.jq ];
              meta = with nixpkgs.lib; {
                description = "Assert the captive-portal module is wired into nixos: probe URI, egress allowlist, watcher unit, https refusal";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              j=${payload}
              cp "$j" $out/contract.json
              fail=0
              want() { # want <field> — must be true
                if [ "$(jq -r ".$1" "$j")" = true ]; then
                  echo "PASS  $1" | tee -a $out/report.txt
                else
                  echo "FAIL  $1 = $(jq -c ".$1" "$j")" | tee -a $out/report.txt >&2
                  fail=1
                fi
              }
              # Anti-vacuity first: everything below is about an enabled module.
              want enabled
              want defaultOff
              want uriIsProbe
              want uriPlainHttp
              want probeEnabled
              want responseSet
              want loginPlainHttp
              want egressHasProbeHost
              want egressHasLoginHost
              want hostStripsPort
              want hostStripsUserinfo
              want egressPortStripped
              want cliOnPath
              want watcherPresent
              want watcherRestartAlways
              want watcherInSession
              want watcherNoStartLimit
              want browserIsolated
              want rateLimited
              want httpsRefused
              want autoOpenOffRemovesUnit
              for k in vmOffByDefault vmGuestModuleWired vmGuestStoreIsVerity vmGuestVerityInInitrd \
                vmGuestNoWritableDisk vmGuestNoVsock vmGuestNoSsh vmGuestNoNix vmGuestNoDocker \
                vmGuestNoLockdownClaim vmOrchestratorNotify vmOrchestratorBounded vmViewerOffline \
                vmViewerOwnVt vmTapUnmanaged vmPolkitScoped vmDspCoreRefused vmStoreKeyRefused; do
                want "$k"
              done
              echo "uri: $(jq -r .uri "$j")" >> $out/report.txt
              [ "$fail" -eq 0 ] || { echo "captive-portal-contract: FAILED" >&2; exit 1; }
              echo "captive-portal-contract: 39 checks passed" | tee -a $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════════
        # Portal-VM activation reference — Design F, the build half.
        #
        # Builds the guest image nixosConfigurations.nixos would boot with
        # browser.kind = "microvm" (Firefox closure + erofs: minutes, disk, no
        # KVM) and asserts, against the REAL artifacts:
        #   - the verity tree verifies the store disk, and re-deriving the tree
        #     from the disk with the manifest's own recipe gives the same root:
        #     the reference is reproducible from the image, not just recorded
        #   - the launcher's baked reference is sha256(manifest.json)
        #   - kernel/initrd/tree/policy hashes in the manifest match the files
        #   - the real launcher's `verify` accepts it, and refuses a manifest
        #     that is one byte off (a copy, via a patched wrapper env)
        #   - a manifest signature from a throwaway key verifies; a tampered
        #     copy, another namespace and another key do not
        #   - the cmdline claims no lockdown (a no-op on this kernel) and does
        #     not already carry captive.verity=
        # Tamper detection of dm-verity itself is exercised on a small image
        # with the same flags, since flipping bytes in a 1 GiB copy buys nothing.
        #
        # Determinism across builds: `nix build .#captive-vm-image --rebuild`
        # rebuilds the manifest and fails if it differs.
        #
        # Run on demand:  nix build .#captive-vm-reference
        # ════════════════════════════════════════════════════════════════════════
        captive-vm-image =
          (
            (self.nixosConfigurations.nixos.extendModules {
              modules = [{ custom.network.captivePortal.browser.kind = nixpkgs.lib.mkForce "microvm"; }];
            }).config.custom.network.captivePortal.microvm.build.manifest
          );

        captive-vm-reference =
          let
            build = (self.nixosConfigurations.nixos.extendModules {
              modules = [{ custom.network.captivePortal.browser.kind = nixpkgs.lib.mkForce "microvm"; }];
            }).config.custom.network.captivePortal.microvm.build;
            m = build.manifest;
          in
          pkgs.runCommand "captive-vm-reference"
            {
              nativeBuildInputs = with pkgs; [ cryptsetup jq openssh coreutils gnused gnugrep erofs-utils ];
              meta = with nixpkgs.lib; {
                description = "Assert the portal-VM manifest is reproducible from its image and the launcher enforces it";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              M=${m}/manifest.json
              fail=0
              ok() { echo "PASS  $1" | tee -a $out/report.txt; }
              no() { echo "FAIL  $1" | tee -a $out/report.txt >&2; fail=1; }
              t() { local n=$1; shift; if "$@"; then ok "$n"; else no "$n"; fi; }
              f() { local n=$1; shift; if "$@"; then no "$n"; else ok "$n"; fi; }
              q() { jq -er "$1" "$M"; }
              s() { sha256sum "$1" | cut -c1-64; }

              root=$(q .store.verity.root)
              store=$(q .store.path)
              tree=$(q .store.verity.hashTree)
              t "verity: the tree verifies the store disk" veritysetup verify "$store" "$tree" "$root"
              salt=$(s "$store")
              uuid=$(printf '%s' "$salt" | sed -E 's/^(.{8})(.{4})(.{4})(.{4})(.{12}).*/\1-\2-\3-\4-\5/')
              veritysetup format --hash=sha256 --data-block-size=4096 --hash-block-size=4096 \
                --salt="$salt" --uuid="$uuid" "$store" again.img > again.txt
              t "verity: re-deriving from the disk gives the manifest's root" \
                test "$(sed -n 's/^Root hash:[[:space:]]*//p' again.txt)" = "$root"
              t "verity: and a byte-identical tree" cmp -s again.img "$tree"

              ref=$(cat ${m}/reference)
              t "reference: is sha256(manifest.json)" test "$ref" = "$(s "$M")"
              t "reference: is the value baked into the launcher" \
                grep -q "CVM_REFERENCE.*$ref" ${build.launcher}/bin/captive-vm-run
              t "hashes: kernel" test "$(s "$(q .kernel.path)")" = "$(q .kernel.sha256)"
              t "hashes: initrd" test "$(s "$(q .initrd.path)")" = "$(q .initrd.sha256)"
              t "hashes: hash tree" test "$(s "$tree")" = "$(q .store.verity.hashTreeSha256)"
              t "hashes: egress policy" test "$(s "$(q .policy.nft)")" = "$(q .policy.nftSha256)"
              f "cmdline: claims no lockdown (a no-op on the stock kernel)" grep -q 'lockdown=' <<< "$(q .cmdline)"
              f "cmdline: does not carry captive.verity= itself" grep -q 'captive.verity=' <<< "$(q .cmdline)"
              t "cmdline: boots the guest's own init" grep -q 'init=/nix/store/' <<< "$(q .cmdline)"

              # The real launcher, pointed at a scratch run dir and a stand-in
              # /dev/kvm (the sandbox has none).
              mkdir -p dev run
              ln -s /dev/null dev/kvm
              t "launcher: verify accepts the built image" \
                env CVM_RUNDIR=$PWD/run CVM_DEVDIR=$PWD/dev ${build.launcher}/bin/captive-vm-run verify
              cp "$M" m2.json
              sed -i 's/reboot=t/reboot=T/' m2.json
              t "launcher: the tampered copy really differs" test "$(s m2.json)" != "$ref"
              # Same script, same reference, same env as the wrapper — only the
              # manifest differs, so a refusal can only be the reference check.
              f "launcher: refuses a manifest one byte off" \
                env CVM_RUNDIR=$PWD/run CVM_DEVDIR=$PWD/dev CVM_MANIFEST=$PWD/m2.json \
                CVM_REFERENCE="$ref" CVM_QEMU=/nonexistent \
                bash ${./modules/captive-portal/bin/captive-vm-run.sh} verify

              ssh-keygen -q -t ed25519 -N "" -f key
              ssh-keygen -q -t ed25519 -N "" -f other
              ssh-keygen -Y sign -q -f key -n oligarchy-captive-vm < "$M" > sig
              printf 'captive-vm namespaces="oligarchy-captive-vm" %s\n' "$(cut -d' ' -f1,2 key.pub)" > allowed
              printf 'captive-vm namespaces="oligarchy-captive-vm" %s\n' "$(cut -d' ' -f1,2 other.pub)" > allowed-other
              v() { ssh-keygen -Y verify -f "$1" -I captive-vm -n "$2" -s sig < "$3" > /dev/null 2>&1; }
              t "signature: verifies" v allowed oligarchy-captive-vm "$M"
              f "signature: a tampered manifest does not verify" v allowed oligarchy-captive-vm m2.json
              f "signature: another namespace does not verify" v allowed other-namespace "$M"
              f "signature: another key does not verify" v allowed-other oligarchy-captive-vm "$M"

              # dm-verity's own tamper detection, with the manifest's exact flags.
              mkdir -p tiny/store
              for i in $(seq 1 64); do head -c $((i * 997)) /dev/urandom > tiny/store/f$i; done
              mkfs.erofs -T 0 --all-root tiny.erofs tiny/store > /dev/null
              ts=$(s tiny.erofs)
              tu=$(printf '%s' "$ts" | sed -E 's/^(.{8})(.{4})(.{4})(.{4})(.{12}).*/\1-\2-\3-\4-\5/')
              veritysetup format --hash=sha256 --data-block-size=4096 --hash-block-size=4096 \
                --salt="$ts" --uuid="$tu" tiny.erofs tiny.tree > tiny.txt
              troot=$(sed -n 's/^Root hash:[[:space:]]*//p' tiny.txt)
              t "verity/tamper: clean image verifies" veritysetup verify tiny.erofs tiny.tree "$troot"
              printf '\x55' | dd of=tiny.erofs bs=1 seek=$(( $(stat -c %s tiny.erofs) / 2 + 7 )) conv=notrunc status=none
              f "verity/tamper: one flipped byte is caught" veritysetup verify tiny.erofs tiny.tree "$troot"

              cp "$M" $out/manifest.json
              echo "reference: $ref" | tee -a $out/report.txt
              [ "$fail" -eq 0 ] || { echo "captive-vm-reference: FAILED" >&2; exit 1; }
              echo "captive-vm-reference: all checks passed" | tee -a $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════════
        # Network posture contract — docs/networking-design-spec (Designs C–E).
        #
        # Pure eval of nixosConfigurations.nixos (plus three cheap overrides
        # for the trusted-Wi-Fi module). Every line here is a thing
        # configuration.nix says in one place and nothing at runtime complains
        # about when it drifts back:
        #   - resolved carries no global "~." routing domain
        #   - NM: connection.mdns = 0 and connection.llmnr = 0 (Avahi owns
        #     .local; resolved must not be a second responder)
        #   - NM: wifi.cloned-mac-address = stable (the real MAC never goes
        #     out on a public SSID) while ethernet stays preserve
        #   - Avahi is still on with nss-mdns (the reason mdns=0 is safe)
        #   - resolved still on, dnssec allow-downgrade, DoT opportunistic
        #     (the combination the captive-portal VM gate was written against)
        #   - firewall: no 22 and no 443 in the interface-agnostic list; 22 on
        #     tailscale0 only
        #   - custom.network.trustedWifi renders `psk=$VAR` (never a literal),
        #     pins DNS with ignore-auto-dns, refuses a literal-looking pskVar,
        #     refuses profiles with no secrets source and refuses a secrets
        #     file that lives in the world-readable store
        #
        # Run on demand:  nix build .#network-posture-contract
        # ════════════════════════════════════════════════════════════════════════
        network-posture-contract =
          let
            lib' = nixpkgs.lib;
            c = self.nixosConfigurations.nixos.config;
            nm = c.networking.networkmanager;
            cc = nm.connectionConfig;
            fw = c.networking.firewall;

            # Lists of modules, not `//`: an attrset update would replace the
            # whole `custom` attribute and silently drop the sample profile.
            override = ms: (self.nixosConfigurations.nixos.extendModules { modules = ms; }).config;
            sample = {
              custom.network.trustedWifi.home = {
                ssid = "Contract Net";
                pskVar = "HOME_PSK";
                dns = [ "9.9.9.9" "149.112.112.112" ];
                priority = 20;
              };
            };
            # A runtime path, never a store path: the module refuses those
            # (asserted below) because the store is world-readable. Nothing is
            # read at eval; the profile is rendered with `$HOME_PSK`.
            source = { custom.network.trustedWifiSecretsFile = "/run/secrets/wifi-env"; };
            storePath = override [ sample { custom.network.trustedWifiSecretsFile = pkgs.writeText "wifi-env" "HOME_PSK=unused\n"; } ];
            withSecrets = override [ sample source ];
            # The sops route with no encrypted file in the tree. hosts/asher
            # already evaluates with custom.secrets.enable on, so enabling it
            # alone is safe; only `.assertions` is forced below, never the sops
            # manifest, so the missing `./secrets/wifi.enc.env` path literal is
            # never touched and the module's own assertion is what answers.
            wifiSopsMissing = override [ sample { custom.secrets.enable = true; custom.secrets.wifi.enable = true; } ];
            rendered = withSecrets.networking.networkmanager.ensureProfiles.profiles.home;
            noSource = override [ sample ];
            # pskVar = "hunter2" must die in the option type, which is a throw
            # tryEval can see once the value is forced.
            literalPsk = builtins.tryEval (builtins.deepSeq
              (override [ sample source { custom.network.trustedWifi.home.pskVar = lib'.mkForce "hunter2"; } ]).networking.networkmanager.ensureProfiles.profiles
              true);

            payload = pkgs.writeText "network-posture-contract.json" (builtins.toJSON {
              # ── stage 3: firewall + profiles ──
              sshNotGlobal = !(lib'.elem 22 fw.allowedTCPPorts);
              tlsNotGlobal = !(lib'.elem 443 fw.allowedTCPPorts);
              sshOnTailscale = lib'.elem 22 (fw.interfaces.tailscale0.allowedTCPPorts or [ ]);
              profileRendersPskVar = rendered.wifi-security.psk == "$HOME_PSK";
              profileIsWifiPsk = rendered.wifi-security.key-mgmt == "wpa-psk" && rendered.wifi.ssid == "Contract Net";
              profilePinsDns = rendered.ipv4.dns == "9.9.9.9;149.112.112.112;" && rendered.ipv4.ignore-auto-dns == true;
              profilePriority = rendered.connection.autoconnect-priority == 20;
              profileEnvFileWired = lib'.length withSecrets.networking.networkmanager.ensureProfiles.environmentFiles == 1;
              noSecretsSourceRefused = lib'.any
                (a: !a.assertion && lib'.hasInfix "no secrets source" a.message)
                noSource.assertions;
              literalPskRefused = !literalPsk.success;
              storePathSecretsRefused = lib'.any
                (a: !a.assertion && lib'.hasInfix "must not be a Nix store path" a.message)
                storePath.assertions;
              wifiSopsMissingFileRefused = lib'.any
                (a: !a.assertion && lib'.hasInfix "wifi.enc.env" a.message)
                wifiSopsMissing.assertions;
              # ── stage 2: resolver, mDNS, MAC ──
              networkManagerOn = nm.enable;
              resolvedOn = c.services.resolved.enable;
              noGlobalRoutingDomain = !(lib'.elem "~." c.services.resolved.domains);
              dnssecAllowDowngrade = c.services.resolved.dnssec == "allow-downgrade";
              dotOpportunistic = c.services.resolved.dnsovertls == "opportunistic";
              mdnsOff = (cc."connection.mdns" or null) == 0;
              llmnrOff = (cc."connection.llmnr" or null) == 0;
              # NM's per-connection value is a floor; resolved's global is the
              # ceiling, and it opens the 5353/5355 sockets for every link NM
              # does not manage. .#test-mdns-single-responder found resolved on
              # 5353 with the two lines above green.
              resolvedMdnsGlobalOff = lib'.hasInfix "MulticastDNS=no" c.services.resolved.extraConfig;
              resolvedLlmnrOff = c.services.resolved.llmnr == "false";
              wifiMacStable = (cc."wifi.cloned-mac-address" or null) == "stable";
              ethernetMacPreserve = (cc."ethernet.cloned-mac-address" or null) == "preserve";
              avahiOn = c.services.avahi.enable && c.services.avahi.nssmdns4;
              nmUsesResolved = nm.dns == "systemd-resolved";
            });
          in
          pkgs.runCommand "network-posture-contract"
            {
              nativeBuildInputs = [ pkgs.jq ];
              meta = with nixpkgs.lib; {
                description = "Assert the LAN posture in configuration.nix: no ~. routing domain, Avahi alone on mDNS, LLMNR off, stable Wi-Fi MAC";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              j=${payload}
              cp "$j" $out/contract.json
              fail=0
              want() {
                if [ "$(jq -r ".$1" "$j")" = true ]; then
                  echo "PASS  $1" | tee -a $out/report.txt
                else
                  echo "FAIL  $1 = $(jq -c ".$1" "$j")" | tee -a $out/report.txt >&2
                  fail=1
                fi
              }
              # Anti-vacuity: the posture is about NM + resolved + Avahi all on.
              want networkManagerOn
              want resolvedOn
              want avahiOn
              want nmUsesResolved
              want noGlobalRoutingDomain
              want dnssecAllowDowngrade
              want dotOpportunistic
              want mdnsOff
              want llmnrOff
              want resolvedMdnsGlobalOff
              want resolvedLlmnrOff
              want wifiMacStable
              want ethernetMacPreserve
              want sshNotGlobal
              want tlsNotGlobal
              want sshOnTailscale
              want profileRendersPskVar
              want profileIsWifiPsk
              want profilePinsDns
              want profilePriority
              want profileEnvFileWired
              want noSecretsSourceRefused
              want literalPskRefused
              want storePathSecretsRefused
              want wifiSopsMissingFileRefused
              [ "$fail" -eq 0 ] || { echo "network-posture-contract: FAILED" >&2; exit 1; }
              echo "network-posture-contract: 25 checks passed" | tee -a $out/report.txt
            '';

        # ════════════════════════════════════════════════════════════════════
        # blocklists-pinning-contract — eval gate for the sha256 feed pins.
        #
        # Three things an eval gate can prove, and one it must not be mistaken
        # for. It proves (a) the pinFeeds/pins options exist on the module,
        # (b) pinFeeds=true refuses a configuration whose sources lack pins
        # (the assertion fires), and (c) pinFeeds=false does NOT refuse —
        # bootstrap mode must work. What it does NOT prove is that a hash
        # mismatch at fetch time is rejected; that lives in the VM test
        # (tests/default.nix -A ip-blocklists) because an eval-only gate over
        # a fetcher is exactly the windscribe-app failure mode — green
        # structural assertions over a subsystem that did not work.
        #
        # Run on demand:  nix build .#blocklists-pinning-contract
        # ════════════════════════════════════════════════════════════════════
        blocklists-pinning-contract =
          let
            lib' = nixpkgs.lib;
            base = self.nixosConfigurations.nixos;
            override = ms: (base.extendModules { modules = ms; }).config;

            # pinFeeds=true, no pins declared → assertion must fire.
            # mkForce so the local.nix override (pinFeeds=true with pins) does
            # not collide — we are testing the assertion, not the merge.
            noPins = override [
              {
                networking.firewall.blocklists = {
                  enable = lib'.mkForce true;
                  pinFeeds = lib'.mkForce true;
                  pins = lib'.mkForce { };
                  # feeds must be non-empty (assertion) — keep the default 4
                  # but the local.nix override may have narrowed them; force
                  # the full set so all 5 source ids are checked.
                  feeds = lib'.mkForce [ "ipsum" "spamhaus-drop" "blocklist-de" "cins" ];
                };
              }
            ];
            noPinsRefused = lib'.any
              (a: !a.assertion && lib'.hasInfix "pinFeeds=true requires every feed" a.message)
              noPins.assertions;

            # pinFeeds=false, no pins → must NOT refuse (bootstrap mode).
            bootstrap = override [
              {
                networking.firewall.blocklists = {
                  enable = lib'.mkForce true;
                  pinFeeds = lib'.mkForce false;
                  pins = lib'.mkForce { };
                  feeds = lib'.mkForce [ "ipsum" "spamhaus-drop" "blocklist-de" "cins" ];
                };
              }
            ];
            bootstrapHasNoPinAssertion = lib'.any
              (a: !a.assertion && lib'.hasInfix "pinFeeds=true requires every feed" a.message)
              bootstrap.assertions;

            # pinFeeds=true with all pins present → must NOT refuse.
            allPinned = override [
              {
                networking.firewall.blocklists = {
                  enable = lib'.mkForce true;
                  pinFeeds = lib'.mkForce true;
                  feeds = lib'.mkForce [ "ipsum" "spamhaus-drop" "blocklist-de" "cins" ];
                  pins = lib'.mkForce {
                    ipsum-L3 = "70cca73919cf4cbb255241739fb3ec4bbf49a325fe15a9d21cb68499325d4806";
                    spamhaus-drop-v4 = "389cf225e4fc862c4d78d5a82c871e12d7b95ff6a056992f24b021003c2e68cf";
                    spamhaus-drop-v6 = "13b02909366ea22be6a27073fda3b6068044a83eac93ad61acdb78f2a388f127";
                    blocklist-de = "7548cd61983cf8d3e15cf094410c6ef8e3e8ac0e9b521eaadd4fbf1bdbce99a9";
                    cins = "91f21164c87db5c5fb33ab779e171c594406f7f2341f1d2f2b0503819898d0e9";
                  };
                };
              }
            ];
            allPinnedHasNoPinAssertion = lib'.any
              (a: !a.assertion && lib'.hasInfix "pinFeeds=true requires every feed" a.message)
              allPinned.assertions;

            payload = pkgs.writeText "blocklists-pinning-contract.json" (builtins.toJSON {
              pinFeedsOptionExists = allPinned.networking.firewall.blocklists.pinFeeds;
              pinsOptionExists = allPinned.networking.firewall.blocklists.pins != { };
              pinTrueNoPinsRefused = noPinsRefused;
              pinFalseNoPinsAllowed = !bootstrapHasNoPinAssertion;
              pinTrueAllPinsAllowed = !allPinnedHasNoPinAssertion;
            });
          in
          pkgs.runCommand "blocklists-pinning-contract"
            {
              nativeBuildInputs = [ pkgs.jq ];
              meta = with nixpkgs.lib; {
                description = "Assert blocklist feed sha256 pins: pinFeeds=true refuses unpinned sources, false allows bootstrap, true+all-pins passes.";
                license = licenses.bsd3;
                platforms = platforms.linux;
              };
            }
            ''
              mkdir -p $out
              j=${payload}
              cp "$j" $out/contract.json
              fail=0
              want() {
                if [ "$(jq -r ".$1" "$j")" = true ]; then
                  echo "PASS  $1" | tee -a $out/report.txt
                else
                  echo "FAIL  $1 = $(jq -c ".$1" "$j")" | tee -a $out/report.txt >&2
                  fail=1
                fi
              }
              want pinFeedsOptionExists
              want pinsOptionExists
              want pinTrueNoPinsRefused
              want pinFalseNoPinsAllowed
              want pinTrueAllPinsAllowed
              [ "$fail" -eq 0 ] || { echo "blocklists-pinning-contract: FAILED" >&2; exit 1; }
              echo "blocklists-pinning-contract: 5 checks passed" | tee -a $out/report.txt
            '';
      };

      # ════════════════════════════════════════════════════════════════════════
      # Checks & Formatter
      # `nix flake check` now evaluates AND builds the full system closure —
      # the same artifact nixos-rebuild would produce. Heavy but honest.
      # For a fast eval-only smoke test use:
      #   nixos-rebuild dry-build --flake .#nixos
      # ════════════════════════════════════════════════════════════════════════
      checks.${system} = {
        system = self.nixosConfigurations.nixos.config.system.build.toplevel;
      };

      formatter.${system} = pkgs.nixfmt-rfc-style;

      # Helpers for building things outside NixOS. mkSlackwareTxz packs a
      # Slackware .txz (docs/slackware-export.md); call it with a pkgs:
      #   (oligarchy.lib.mkSlackwareTxz { inherit pkgs; }) { ... }
      # mkClosureTarball writes the runtime closure of any derivation as a
      # plain tar of nix/store trees, the input monarchy-nix2txz.sh expects.
      lib = {
        mkSlackwareTxz = import ./lib/mkSlackwareTxz.nix;
        mkStaticExsecutorCProgram = import ./lib/mkStaticExsecutorCProgram.nix;
        mkClosureTarball = import ./lib/mkClosureTarball.nix;
      };

      # ════════════════════════════════════════════════════════════════════════
      # BIOS UMA/iGPU-carve-out unlock tooling — deliberately isolated from
      # devShells.default and from every nixosConfiguration. Entered by hand
      # only: `nix develop .#bios-tools`. See docs/bios-uma-unlock.md — this
      # is real firmware modification with real bricking risk; nothing here
      # runs automatically or is part of any build/boot path.
      # ════════════════════════════════════════════════════════════════════════
      devShells.${system} = {
        bios-tools = pkgs.mkShell {
          buildInputs = [
            pkgs.flashrom
            pkgs.uefitool
            pkgs.chipsec
            pkgs.ifrextractor-rs

            (pkgs.writeShellScriptBin "oligarchy-bios-uma-unlock" ''
              set -euo pipefail

              usage() {
                echo "Usage:"
                echo "  oligarchy-bios-uma-unlock read  <VarName> <VarGuid>"
                echo "  oligarchy-bios-uma-unlock write <VarName> <VarGuid> <offset> <hex-byte> --backup <path>"
                echo
                echo "Read docs/bios-uma-unlock.md in full before using 'write'."
                exit 1
              }

              [ $# -ge 1 ] || usage
              cmd="$1"; shift

              case "$cmd" in
                read)
                  [ $# -eq 2 ] || usage
                  name="$1"; guid="$2"
                  tmp=$(mktemp)
                  echo "+ chipsec_util uefi var-read '$name' '$guid' '$tmp'"
                  sudo chipsec_util uefi var-read "$name" "$guid" "$tmp"
                  echo "== hex dump =="
                  xxd "$tmp"
                  rm -f "$tmp"
                  ;;
                write)
                  [ $# -eq 6 ] && [ "$5" = "--backup" ] || usage
                  name="$1" guid="$2" offset="$3" newbyte="$4" backup="$6"

                  [ -s "$backup" ] || { echo "Backup file '$backup' missing or empty — refusing to continue." >&2; exit 1; }

                  echo "This will modify a live UEFI Setup NVRAM variable on this machine."
                  echo "Variable: $name  GUID: $guid  offset: $offset  new byte: $newbyte"
                  echo "Confirmed backup present at: $backup"
                  echo
                  echo "Have you (a) read docs/bios-uma-unlock.md in full, (b) independently"
                  echo "identified this exact offset from YOUR OWN BIOS dump via IFRExtractor"
                  echo "(not a guess), and (c) got the machine on AC power with no other"
                  echo "critical work in progress?"
                  echo
                  read -r -p "Type exactly: I ACCEPT THE BRICK RISK   " confirm
                  [ "$confirm" = "I ACCEPT THE BRICK RISK" ] || { echo "Aborted."; exit 1; }

                  cur=$(mktemp); new=$(mktemp)
                  sudo chipsec_util uefi var-read "$name" "$guid" "$cur"
                  echo "== current value =="; xxd "$cur"

                  cp "$cur" "$new"
                  printf "$(printf '\\x%s' "$newbyte")" | dd of="$new" bs=1 seek="$offset" count=1 conv=notrunc status=none

                  echo "== proposed new value =="; xxd "$new"
                  read -r -p "Write this? [y/N] " go
                  [ "$go" = "y" ] || [ "$go" = "Y" ] || { echo "Aborted, nothing written."; rm -f "$cur" "$new"; exit 1; }

                  sudo chipsec_util uefi var-write "$name" "$guid" "$new"

                  verify=$(mktemp)
                  sudo chipsec_util uefi var-read "$name" "$guid" "$verify"
                  echo "== read-back after write =="; xxd "$verify"
                  cmp -s "$new" "$verify" && echo "Verified: variable now matches what was written." \
                    || echo "WARNING: read-back does not match what was written — investigate before rebooting."
                  rm -f "$cur" "$new" "$verify"
                  ;;
                *) usage ;;
              esac
            '')
          ];

          shellHook = ''
            echo "bios-tools shell — read docs/bios-uma-unlock.md before doing anything."
            echo "This shell can modify live firmware NVRAM. Nothing here runs unless you run it."
          '';
        };

        # ════════════════════════════════════════════════════════════════════════
        # Development Shell with Testing Tools
        # ════════════════════════════════════════════════════════════════════════
        default = pkgs.mkShell {
          buildInputs = with pkgs; [
            # Core Nix development
            nil # Nix LSP
            nixpkgs-fmt
            nixfmt-rfc-style
            trvthnvke.packages.${system}.trvthnvke # docs claim gate (`trvthnvke verify --fail`)
            nix-tree # Explore Nix store
            nix-diff # Compare Nix derivations
            nvd # NixOS version diff

            # VM / virtualization tools
            qemu # Full QEMU (for manual VM testing)
            virt-manager # GUI for VM management
            libvirt # Virtualization library
            virt-viewer # Minimal SPICE client

            # Network testing
            nmap # Network scanner
            iperf3 # Network bandwidth tester
            tcpdump # Packet analyzer
            wireshark-cli # CLI Wireshark (tshark)

            # Debugging
            gdb # Debugger
            strace # System call tracer
            ltrace # Library call tracer
            lsof # List open files
            # netstat-nat removed (no longer in nixpkgs)

            # System analysis
            htop # Process viewer
            iftop # Network traffic monitor
            iotop # I/O monitor
            atop # Advanced system monitor
          ];

          shellHook = ''
            echo "╔════════════════════════════════════════════════════════════════╗"
            echo "║              Oligarchy NixOS Development Shell                 ║"
            echo "╠════════════════════════════════════════════════════════════════╣"
            echo "║ Commands:                                                      ║"
            echo "║   nix flake check                  - eval + build system       ║"
            echo "║   nixos-rebuild dry-build \\                                    ║"
            echo "║     --flake .#nixos                - fast eval smoke test      ║"
            echo "║   nix build .#iso                  - build installer ISO       ║"
            echo "║   nix build .#malwareScan          - YARA-scan the closure     ║"
            echo "║   nix build .#trvthnvke-docs       - docs drift gate           ║"
            echo "║   nix fmt                          - format Nix sources        ║"
            echo "║   nvd diff /run/current-system ./result - diff closures        ║"
            echo "║   oligarchy-security status        - live security posture     ║"
            echo "║                                                                ║"
            echo "║ Tools: nix-tree, nix-diff, htop, iftop, tshark, qemu           ║"
            echo "╚════════════════════════════════════════════════════════════════╝"
          '';
        };
      };
    };
}
