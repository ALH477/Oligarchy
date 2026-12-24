# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 DeMoD LLC.
#
# Terminus Developer Edition — thin local-checkout override on top of custom.demod.
# Wraps a developer's local unified-UI working tree and pre-built binary for live
# Lua iteration. End users should enable `custom.demod.enable = true` instead,
# which installs the packaged `demod`, `demod-mixer`, and `demod-dsp-studio` apps.
# `demod-rt-autolink` is shared from `modules/demod/default.nix` so both modules
# can be enabled together without colliding.
{ config, lib, pkgs, ... }:

let
  cfg = config.custom.terminus-dev;

  # Path to the local unified-UI working tree (developer machine only)
  unifiedUiDir = "/home/${config.custom.user.name}/Downloads/unified-UI";

  # Pre-built binary (built once with `nix build .#demod-desktop-developer`)
  stackBin = "/home/${config.custom.user.name}/.local/bin/terminus-stack/bin/demod-desktop-developer";

  terminus-launcher = pkgs.writeShellScriptBin "terminus" ''
    if [ ! -d "${unifiedUiDir}" ]; then
      echo "terminus: local dev tree not found at ${unifiedUiDir}" >&2
      echo "For the packaged host application, enable custom.demod.enable = true and run 'demod'." >&2
      exit 1
    fi
    if [ ! -x "${stackBin}" ]; then
      echo "terminus: local dev binary not found at ${stackBin}" >&2
      echo "Build it with 'nix build .#demod-desktop-developer' or use the packaged 'demod' command." >&2
      exit 1
    fi
    export DEMOD_APP_DIR="${unifiedUiDir}"
    exec "${stackBin}" "$@"
  '';

  terminus-dsp = pkgs.writeShellScriptBin "terminus-dsp" ''
    # DSP Studio standalone (no RT engine needed for GUI-only work)
    uiBin="/home/${config.custom.user.name}/demod-ui/demod-ui"
    if [ ! -x "$uiBin" ] || [ ! -f "${unifiedUiDir}/dsp/dsp_studio.lua" ]; then
      echo "terminus-dsp: local dev tree/binary missing ($uiBin or ${unifiedUiDir}/dsp/dsp_studio.lua)" >&2
      echo "For the packaged app, enable custom.demod.enable = true and run 'demod-dsp-studio'." >&2
      exit 1
    fi
    exec "$uiBin" "${unifiedUiDir}/dsp/dsp_studio.lua" "$@"
  '';

  terminus-desktop = pkgs.makeDesktopItem {
    name = "terminus";
    desktopName = "Terminus Dev";
    comment = "DeMoD Terminus — local developer checkout override";
    exec = "terminus";
    icon = "applications-system";
    categories = [ "Development" "AudioVideo" ];
    startupNotify = false;
  };

  terminus-dsp-desktop = pkgs.makeDesktopItem {
    name = "terminus-dsp";
    desktopName = "Terminus DSP Studio (Dev)";
    comment = "DeMoD DSP Studio — local developer checkout override";
    exec = "terminus-dsp";
    icon = "applications-system";
    categories = [ "Development" "AudioVideo" ];
    startupNotify = false;
  };

  terminus-dsp-connect = pkgs.writeShellScriptBin "terminus-dsp-connect" ''
    # Route Terminus Dev audio through the ArchibaldOS DSP VM's engine.
    # Usage: terminus-dsp-connect [start|stop|status]
    #
    # This host joins the guest's NetJack2 manager with the dsp-netjack user
    # unit (PipeWire's netjack2 driver); the guest shows up here as
    # dsp-vm.sink (into its engine) and dsp-vm.source (out of it). It used to
    # start dsp-netjack-bridge and link `demod-rt:output_FL` to
    # `archibaldos-dsp:capture_1`: the bridge could not form a link, and
    # demod-rt's ports are out_L/out_R, so neither link ever existed.
    set -e
    ACTION="''${1:-status}"
    LINK="dsp-netjack"
    VM="${config.custom.vm.dsp.name}"

    case "$ACTION" in
      start)
        echo "Starting DSP VM..."
        sudo systemctl start "''${VM}.service"
        systemctl --user start "''${LINK}.service"
        echo "Waiting for the guest's NetJack2 manager..."
        for _ in $(seq 1 90); do
          pw-link -i 2>/dev/null | grep -qx 'dsp-vm.sink:playback_1' && break
          sleep 1
        done
        pw-link -i 2>/dev/null | grep -qx 'dsp-vm.sink:playback_1' \
          || { echo "dsp-vm.sink never appeared: is the guest up? (dsp-status)" >&2; exit 1; }
        echo "Connecting Terminus Dev to the DSP VM..."
        pw-link "demod-rt:out_L" "dsp-vm.sink:playback_1" 2>/dev/null || true
        pw-link "demod-rt:out_R" "dsp-vm.sink:playback_2" 2>/dev/null || true
        # The engine's return to the default speakers.
        pw-link "dsp-vm.source:capture_1" "$(pw-link -i | grep -m1 'alsa.*:playback_FL')" 2>/dev/null || true
        pw-link "dsp-vm.source:capture_2" "$(pw-link -i | grep -m1 'alsa.*:playback_FR')" 2>/dev/null || true
        echo "Done. Terminus Dev -> DSP VM engine -> speakers"
        ;;
      stop)
        echo "Stopping NetJack2 to the DSP VM..."
        systemctl --user stop "''${LINK}.service"
        echo "Stopping DSP VM..."
        sudo systemctl stop "''${VM}.service"
        ;;
      status)
        echo "=== DSP VM ==="
        systemctl is-active "''${VM}.service" 2>/dev/null || echo "inactive"
        echo "=== NetJack2 (dsp-netjack) ==="
        systemctl --user is-active "''${LINK}.service" 2>/dev/null || echo "inactive"
        echo "=== Ports ==="
        { pw-link -o; pw-link -i; } 2>/dev/null | grep -E "dsp-vm|demod-rt" || echo "no DSP ports visible"
        ;;
      *)
        echo "Usage: terminus-dsp-connect [start|stop|status]"
        exit 1
        ;;
    esac
  '';
in
{
  options.custom.terminus-dev = {
    enable = lib.mkEnableOption "Terminus developer edition (thin local-checkout override)";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      terminus-launcher
      terminus-dsp
      terminus-dsp-connect
      terminus-desktop
      terminus-dsp-desktop
    ];
  };
}
