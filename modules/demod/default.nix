# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 DeMoD LLC.
#
# First-class host integration for the DeMoD audio/DSP application suite
# (TERMINUS home shell, DeMoD Mixer, DSP Studio, and the local audio engine).
#
# Packages come from the pinned `archibaldos.inputs.demod` flake input so there
# is zero extra flake.lock churn. For professional audio/DSP work, pairing
# `custom.demod.engine = "remote"` with the isolated ArchibaldOS DSP VM
# (`custom.vm.dsp.enable = true`) is recommended over the default local host
# engine.
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.custom.demod;
  terminusDevEnabled = config.custom.terminus-dev.enable or false;

  system = pkgs.stdenv.hostPlatform.system;
  demodInput = inputs.archibaldos.inputs.demod;
  demodPkgs = demodInput.packages.${system};

  demodUi = demodPkgs.demod-ui;
  demodMixerPkg = demodPkgs.demod-mixer;
  demodRt = demodPkgs.demod-rt;
  demodOrchestrator = demodPkgs.demod-orchestrator;

  dspGuestAddr = lib.attrByPath [ "custom" "vm" "dsp" "network" "routed" "guestAddress" ] "10.78.0.2" config;

  demodIcon = pkgs.runCommand "demod-icon" { } ''
    install -Dm644 ${../../assets/demod.svg} $out/share/icons/hicolor/scalable/apps/demod.svg
  '';

  demodLauncher = pkgs.writeShellScriptBin "demod" (
    if cfg.engine == "local" then ''
      set -euo pipefail
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_UI_BIN="${demodUi}/bin/demod-ui"
      export DEMOD_PATCH_DIR="${demodInput}/apps/terminus/patches"
      export DEMOD_CONTROL_SOCK="''${DEMOD_CONTROL_SOCK:-''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/demod/control.sock}"

      ORCH_PID=""
      cleanup() {
        if [ -n "$ORCH_PID" ]; then
          kill "$ORCH_PID" 2>/dev/null || true
        fi
      }
      trap cleanup EXIT

      if [ ! -S "$DEMOD_CONTROL_SOCK" ]; then
        mkdir -p "$(dirname "$DEMOD_CONTROL_SOCK")" "''${XDG_STATE_HOME:-$HOME/.local/state}/demod"
        "${demodOrchestrator}/bin/demod-orchestrator" \
          --control-socket "$DEMOD_CONTROL_SOCK" \
          --rt-binary "${demodRt}/bin/demod-rt" \
          --data-dir "''${XDG_STATE_HOME:-$HOME/.local/state}/demod" &
        ORCH_PID=$!
        sleep 1
      fi

      "${demodUi}/bin/demod-ui" "${demodInput}/apps/terminus/home.lua" "$@"
    ''
    else ''
      set -euo pipefail
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_UI_BIN="${demodUi}/bin/demod-ui"
      export DEMOD_PATCH_DIR="${demodInput}/apps/terminus/patches"
      export DEMOD_REMOTE_ADDRESS="''${DEMOD_REMOTE_ADDRESS:-${cfg.remoteAddress}}"
      export DEMOD_MIXER_ENGINE="''${DEMOD_MIXER_ENGINE:-remote:${cfg.remoteAddress}}"
      exec "${demodUi}/bin/demod-ui" "${demodInput}/apps/terminus/home.lua" "$@"
    ''
  );

  demodMixerLauncher = pkgs.writeShellScriptBin "demod-mixer" (
    if cfg.engine == "local" then ''
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_CONTROL_SOCK="''${DEMOD_CONTROL_SOCK:-''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/demod/control.sock}"
      exec "${demodMixerPkg}/bin/demod-mixer" "$@"
    ''
    else ''
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_MIXER_ENGINE="''${DEMOD_MIXER_ENGINE:-remote:${cfg.remoteAddress}}"
      exec "${demodMixerPkg}/bin/demod-mixer" "$@"
    ''
  );

  demodDspStudioLauncher = pkgs.writeShellScriptBin "demod-dsp-studio" (
    if cfg.engine == "local" then ''
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_UI_BIN="${demodUi}/bin/demod-ui"
      export DEMOD_PATCH_DIR="${demodInput}/apps/terminus/patches"
      export DEMOD_CONTROL_SOCK="''${DEMOD_CONTROL_SOCK:-''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/demod/control.sock}"
      exec "${demodUi}/bin/demod-ui" "${demodInput}/apps/terminus/dsp/dsp_studio.lua" "$@"
    ''
    else ''
      export SDL_VIDEO_WAYLAND_WMCLASS="DeMoD"
      export SDL_VIDEO_X11_WMCLASS="DeMoD"
      export DEMOD_UI_BIN="${demodUi}/bin/demod-ui"
      export DEMOD_PATCH_DIR="${demodInput}/apps/terminus/patches"
      export DEMOD_REMOTE_ADDRESS="''${DEMOD_REMOTE_ADDRESS:-${cfg.remoteAddress}}"
      exec "${demodUi}/bin/demod-ui" "${demodInput}/apps/terminus/dsp/dsp_studio.lua" "$@"
    ''
  );

  demodDesktop = pkgs.makeDesktopItem {
    name = "demod";
    desktopName = "DeMoD";
    genericName = "Audio & DSP Workstation";
    comment = "DeMoD TERMINUS unified audio and DSP shell";
    exec = "demod";
    icon = "demod";
    startupWMClass = "DeMoD";
    categories = [ "AudioVideo" "Audio" "Music" ];
    startupNotify = false;
  };

  demodMixerDesktop = pkgs.makeDesktopItem {
    name = "demod-mixer";
    desktopName = "DeMoD Mixer";
    genericName = "Audio Mixer";
    comment = "Touch-first channel strips for the DeMoD audio engine";
    exec = "demod-mixer";
    icon = "demod";
    startupWMClass = "DeMoD";
    categories = [ "AudioVideo" "Audio" "Mixer" ];
    startupNotify = false;
  };

  demodDspStudioDesktop = pkgs.makeDesktopItem {
    name = "demod-dsp-studio";
    desktopName = "DeMoD DSP Studio";
    genericName = "DSP Effects & Synth Rack";
    comment = "DeMoD DSP Studio standalone effects rack and synth";
    exec = "demod-dsp-studio";
    icon = "demod";
    startupWMClass = "DeMoD";
    categories = [ "AudioVideo" "Audio" "Music" ];
    startupNotify = false;
  };

  # ── demod-rt auto-link ─────────────────────────────────────────────────────
  # PipeWire does not connect demod-rt's outputs to anything, so a freshly
  # launched local engine is silent until someone runs pw-link by hand, and the
  # links die with the process.
  #
  # Shared cleanly between custom.demod (local mode) and custom.terminus-dev so
  # both can be enabled on the same host without colliding on the unit name.
  # It only acts when demod-rt:out_L has NO outgoing link, so manual routing —
  # notably terminus-dsp-connect sending demod-rt through the ArchibaldOS DSP
  # VM — is never overridden.
  demod-rt-autolink = pkgs.writeShellScript "demod-rt-autolink" ''
    default_sink() {
      wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null |
        sed -n 's/.*node\.name = "\([^"]*\)".*/\1/p' | head -1
    }

    already_linked() {
      pw-link -l 2>/dev/null | grep -A1 '^demod-rt:out_L$' | grep -q '|->'
    }

    sync_links() {
      pw-link -o 2>/dev/null | grep -qx 'demod-rt:out_L' || return 0
      already_linked && return 0

      sink=$(default_sink)
      [ -n "$sink" ] || return 0

      pw-link "demod-rt:out_L" "$sink:playback_FL" 2>/dev/null || return 0
      pw-link "demod-rt:out_R" "$sink:playback_FR" 2>/dev/null || true
      echo "autolink: demod-rt -> $sink"
    }

    # Reconcile once (covers demod-rt already running), then on every graph change.
    sync_links
    pw-link -m -o 2>/dev/null | while IFS= read -r _; do sync_links; done
  '';
in
{
  imports = [ ./guitar-mode.nix ];

  options.custom.demod = {
    enable = lib.mkEnableOption "DeMoD first-class desktop application suite (TERMINUS, Mixer, DSP Studio)";

    engine = lib.mkOption {
      type = lib.types.enum [ "local" "remote" ];
      default = "local";
      description = ''
        Where the DeMoD audio engine runs:
        - "local" (default): runs demod-orchestrator + demod-rt on the host as a
          PipeWire-backed systemd user service (zero-VM convenience setup).
        - "remote": connects to a remote DeMoD engine over DCF at
          `custom.demod.remoteAddress` and disables the local host engine.
          Recommended for professional audio/DSP work when paired with the
          isolated ArchibaldOS DSP VM (`custom.vm.dsp.enable = true`).
      '';
    };

    remoteAddress = lib.mkOption {
      type = lib.types.str;
      default = "${dspGuestAddr}:47000";
      defaultText = lib.literalExpression ''"''${config.custom.vm.dsp.network.routed.guestAddress}:47000"'';
      description = ''
        Host:port of the remote DeMoD engine's DCF bridge used when
        `custom.demod.engine = "remote"`. Defaults to the ArchibaldOS DSP VM's
        routed address on UDP port 47000.
      '';
    };

    desktopEntries = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install .desktop launchers and icon for DeMoD, DeMoD Mixer, and DeMoD DSP Studio.";
    };

    autolink = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Automatically link local demod-rt outputs to the default PipeWire audio sink.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      environment.systemPackages = [
        demodLauncher
        demodMixerLauncher
        demodDspStudioLauncher
        demodUi
        demodOrchestrator
        demodRt
      ] ++ lib.optionals cfg.desktopEntries [
        demodIcon
        demodDesktop
        demodMixerDesktop
        demodDspStudioDesktop
      ];

      systemd.tmpfiles.rules = [
        "d /etc/demod 0755 root root -"
        "d /etc/demod/presets 0755 root root -"
      ];

      systemd.user.services.demod-engine = lib.mkIf (cfg.engine == "local") {
        description = "DeMoD local audio engine (orchestrator + demod-rt)";
        wantedBy = [ "pipewire.service" ];
        after = [ "pipewire.service" "wireplumber.service" ];
        partOf = [ "pipewire.service" ];
        serviceConfig = {
          RuntimeDirectory = "demod";
          RuntimeDirectoryMode = "0750";
          StateDirectory = "demod";
          ExecStart = "${demodOrchestrator}/bin/demod-orchestrator"
            + " --control-socket %t/demod/control.sock"
            + " --rt-binary ${demodRt}/bin/demod-rt"
            + " --data-dir %S/demod";
          Restart = "on-failure";
          RestartSec = 3;
        };
      };
    })

    (lib.mkIf ((cfg.enable && cfg.engine == "local" && cfg.autolink) || terminusDevEnabled) {
      systemd.user.services.demod-rt-autolink = {
        description = "Link demod-rt outputs to the default PipeWire sink";
        wantedBy = [ "pipewire.service" ];
        after = [ "pipewire.service" "wireplumber.service" ];
        partOf = [ "pipewire.service" ];
        path = with pkgs; [ pipewire wireplumber gnugrep gnused coreutils ];
        serviceConfig = {
          ExecStart = demod-rt-autolink;
          Restart = "always";
          RestartSec = 2;
        };
      };
    })
  ];
}
