# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 DeMoD LLC.
#
# DeMoD Guitar Mode (GitHub issue #13): opt-in low-latency guitar/bass rig on
# top of the DeMoD desktop suite (modules/demod/default.nix).
#
# Everything here is inert unless `custom.demod.guitarMode.enable = true`.
# With the default (false) nothing below touches PipeWire, packages, the
# environment or assertions, so existing hosts evaluate exactly as before.
#
# Enabling it:
#   * asserts `custom.demod.enable = true` (Guitar Mode is part of the DeMoD
#     suite; it does not silently switch the suite on);
#   * adds the PipeWire drop-in pipewire.conf.d/91-demod-guitar-mode.conf via
#     services.pipewire.extraConfig.pipewire."91-demod-guitar-mode". PipeWire
#     merges conf.d fragments in file-name order, so 91-* lands after the
#     persona-owned 20-low-latency clock block and wins for the keys it sets:
#     sample rate, default quantum, min quantum and max quantum;
#   * keeps the PipeWire JACK bridge and RTKit on (both already on for every
#     Oligarchy host; mkDefault lets a host still opt out);
#   * installs a curated nixpkgs guitar/bass stack, puts its LV2 bundles on
#     LV2_PATH, and installs the `oligarchy-guitar-mode` helper.
#
# See docs/demod-guitar-mode.md.
{ config, lib, pkgs, ... }:

let
  cfg = config.custom.demod;
  gm = cfg.guitarMode;

  # Verified present and not broken in this flake's pinned nixpkgs.
  defaultPackages = with pkgs; [
    guitarix # amp / cabinet / pedal simulation, JACK standalone + LV2
    carla # plugin rack / patchbay host (LV2, VST, LADSPA)
    lsp-plugins # EQ, compressors, gates, limiters, analysers
    calf # studio effects suite
    dragonfly-reverb # reverbs
    gxplugins-lv2 # Guitarix LV2 plugin collection
    neural-amp-modeler-lv2 # neural amp model captures (.nam)
    lingot # tuner
    qjackctl # JACK patchbay / transport GUI
    qpwgraph # PipeWire graph manager
    jack-example-tools # jack_lsp / jack_connect
  ];

  packages = if gm.packages == null then defaultPackages else gm.packages;

  lv2Path = lib.concatStringsSep ":" (lib.unique (
    map (p: "${lib.getLib p}/lib/lv2") packages
    ++ map (p: "${p}/lib/lv2") packages
  ));

  confName = "91-demod-guitar-mode";

  hostCommand = {
    guitarix = "${pkgs.guitarix}/bin/guitarix";
    carla = "${pkgs.carla}/bin/carla";
    "demod-dsp-studio" = "demod-dsp-studio";
    none = "";
  }.${gm.host};

  helper = pkgs.writeShellScriptBin "oligarchy-guitar-mode" ''
    # oligarchy-guitar-mode: switch PipeWire between low-latency guitar/bass
    # tracking and the normal desktop buffer, show rig status, launch the host.
    #
    #   oligarchy-guitar-mode status          (default) clock, devices, JACK, DeMoD
    #   oligarchy-guitar-mode on [--launch]   force the tracking quantum
    #   oligarchy-guitar-mode off             force the desktop quantum
    #   oligarchy-guitar-mode reset           drop the forced quantum (back to config)
    #   oligarchy-guitar-mode launch          start the configured host (${gm.host})
    set -uo pipefail

    export PATH="${lib.makeBinPath (with pkgs; [ pipewire wireplumber systemd coreutils gnugrep gnused gawk jack-example-tools util-linux ])}:$PATH"

    TRACKING_QUANTUM=${toString gm.quantum}
    DESKTOP_QUANTUM=${toString gm.desktopQuantum}
    CONFIGURED_RATE=${toString gm.sampleRate}
    HOST_NAME="${gm.host}"
    HOST_CMD="${hostCommand}"
    DROPIN="/etc/pipewire/pipewire.conf.d/${confName}.conf"

    usage() {
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
    }

    meta() { pw-metadata -n settings 0 2>/dev/null; }

    # Value of a settings key, e.g. clock.quantum.
    meta_val() {
      meta | sed -n "s/.*key:'$1'.*value:'\([^']*\)'.*/\1/p" | head -1
    }

    current_quantum() {
      local forced
      forced="$(meta_val clock.force-quantum)"
      if [ -n "$forced" ] && [ "$forced" != "0" ]; then
        printf '%s' "$forced"
      else
        meta_val clock.quantum
      fi
    }

    current_rate() {
      local forced rate
      forced="$(meta_val clock.force-rate)"
      if [ -n "$forced" ] && [ "$forced" != "0" ]; then
        printf '%s' "$forced"
      else
        rate="$(meta_val clock.rate)"
        printf '%s' "''${rate:-$CONFIGURED_RATE}"
      fi
    }

    pipewire_up() { pw-metadata -n settings 0 >/dev/null 2>&1; }

    period_ms() {
      awk -v q="$1" -v r="$2" 'BEGIN { if (r > 0 && q > 0) printf "%.2f", q * 1000.0 / r; else print "?" }'
    }

    force_quantum() {
      if ! pipewire_up; then
        echo "oligarchy-guitar-mode: cannot reach PipeWire (is it running in this user session?)" >&2
        return 1
      fi
      pw-metadata -n settings 0 clock.force-quantum "$1" >/dev/null || return 1
      local rate
      rate="$(current_rate)"
      echo "$2: quantum $1 @ $rate Hz (~$(period_ms "$1" "$rate") ms per period)"
    }

    launch_host() {
      if [ -z "$HOST_CMD" ]; then
        echo "oligarchy-guitar-mode: no host configured (custom.demod.guitarMode.host = \"none\")"
        return 0
      fi
      if ! command -v "$HOST_CMD" >/dev/null 2>&1; then
        echo "oligarchy-guitar-mode: host '$HOST_NAME' ($HOST_CMD) not found" >&2
        return 1
      fi
      echo "Launching $HOST_NAME..."
      setsid -f "$HOST_CMD" >/dev/null 2>&1 </dev/null
    }

    status() {
      echo "DeMoD Guitar Mode"
      if [ -r "$DROPIN" ]; then
        echo "  drop-in:      $DROPIN (present)"
      else
        echo "  drop-in:      $DROPIN (missing)"
      fi
      echo "  configured:   tracking $TRACKING_QUANTUM / desktop $DESKTOP_QUANTUM @ $CONFIGURED_RATE Hz, host $HOST_NAME"

      if pipewire_up; then
        local q rate forced
        q="$(current_quantum)"
        rate="$(current_rate)"
        forced="$(meta_val clock.force-quantum)"
        echo "  pipewire:     running; quantum ''${q:-?} @ ''${rate:-?} Hz (~$(period_ms "''${q:-0}" "''${rate:-0}") ms), force-quantum ''${forced:-0}"
      else
        echo "  pipewire:     not reachable from this session"
      fi

      if command -v wpctl >/dev/null 2>&1 && wpctl status >/dev/null 2>&1; then
        echo "  audio devices:"
        wpctl status 2>/dev/null | sed -n '/Audio/,/Video/p' \
          | grep -E 'Sinks:|Sources:|[0-9]+\.' | sed 's/^/    /'
      fi

      if command -v pw-jack >/dev/null 2>&1 && pw-jack jack_lsp >/dev/null 2>&1; then
        echo "  jack bridge:  ok ($(pw-jack jack_lsp 2>/dev/null | wc -l) ports visible)"
      else
        echo "  jack bridge:  not responding (services.pipewire.jack.enable)"
      fi

      if command -v demod >/dev/null 2>&1; then
        local engine="unknown"
        if command -v systemctl >/dev/null 2>&1; then
          engine="$(systemctl --user is-active demod-engine.service 2>/dev/null || true)"
        fi
        echo "  demod:        installed; demod-engine.service ''${engine:-unknown}"
      else
        echo "  demod:        not installed (custom.demod.enable = false)"
      fi
    }

    case "''${1:-status}" in
      status) status ;;
      on)
        force_quantum "$TRACKING_QUANTUM" "Guitar tracking" || exit 1
        if [ "''${2:-}" = "--launch" ]; then launch_host; fi
        ;;
      off) force_quantum "$DESKTOP_QUANTUM" "Desktop" || exit 1 ;;
      reset)
        pipewire_up || { echo "oligarchy-guitar-mode: cannot reach PipeWire" >&2; exit 1; }
        pw-metadata -n settings 0 clock.force-quantum 0 >/dev/null || exit 1
        echo "Cleared forced quantum; PipeWire falls back to its configured default."
        ;;
      launch) launch_host ;;
      -h | --help | help) usage ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  '';

  desktop = pkgs.makeDesktopItem {
    name = "oligarchy-guitar-mode";
    desktopName = "DeMoD Guitar Mode";
    genericName = "Guitar & Bass Rig";
    comment = "Low-latency guitar/bass tracking: switch PipeWire quantum and open the rig host";
    exec = "oligarchy-guitar-mode on --launch";
    icon = "audio-card";
    terminal = true;
    categories = [ "AudioVideo" "Audio" "Music" ];
  };
in
{
  options.custom.demod.guitarMode = {
    enable = lib.mkEnableOption ''
      DeMoD Guitar Mode: an opt-in low-latency guitar/bass rig. Adds a PipeWire
      clock drop-in, a curated amp-sim / effects stack and the
      `oligarchy-guitar-mode` helper. Requires `custom.demod.enable = true`'';

    sampleRate = lib.mkOption {
      type = lib.types.ints.positive;
      default = 48000;
      description = "PipeWire graph sample rate (`default.clock.rate`) set by the Guitar Mode drop-in.";
    };

    quantum = lib.mkOption {
      type = lib.types.ints.positive;
      default = 64;
      description = ''
        Tracking buffer size in samples (`default.clock.quantum`) set by the
        drop-in and forced live by `oligarchy-guitar-mode on`. 64 samples at
        48 kHz is about 1.3 ms per period.
      '';
    };

    minQuantum = lib.mkOption {
      type = lib.types.ints.positive;
      default = 32;
      description = "Smallest quantum clients may request (`default.clock.min-quantum`).";
    };

    maxQuantum = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2048;
      description = ''
        Largest quantum (`default.clock.max-quantum`). Raised above the persona
        default of 512 so `oligarchy-guitar-mode off` can return to a large
        desktop buffer.
      '';
    };

    desktopQuantum = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1024;
      description = "Quantum forced by `oligarchy-guitar-mode off` for normal desktop use.";
    };

    host = lib.mkOption {
      type = lib.types.enum [ "guitarix" "carla" "demod-dsp-studio" "none" ];
      default = "guitarix";
      description = "Rack/host started by `oligarchy-guitar-mode launch` and `on --launch`.";
    };

    packages = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.package);
      default = null;
      defaultText = lib.literalExpression "curated guitar/bass stack (guitarix, carla, lsp-plugins, calf, dragonfly-reverb, gxplugins-lv2, neural-amp-modeler-lv2, lingot, qjackctl, qpwgraph, jack-example-tools)";
      description = "Guitar/bass packages to install. `null` selects the curated default stack.";
    };
  };

  config = lib.mkIf gm.enable {
    assertions = [
      {
        assertion = cfg.enable;
        message = "custom.demod.guitarMode.enable = true requires custom.demod.enable = true.";
      }
      {
        assertion = gm.minQuantum <= gm.quantum && gm.quantum <= gm.maxQuantum;
        message = "custom.demod.guitarMode: need minQuantum <= quantum <= maxQuantum.";
      }
      {
        assertion = gm.desktopQuantum <= gm.maxQuantum;
        message = "custom.demod.guitarMode: desktopQuantum must be <= maxQuantum.";
      }
    ];

    services.pipewire = {
      enable = lib.mkDefault true;
      jack.enable = lib.mkDefault true;
      extraConfig.pipewire.${confName} = {
        "context.properties" = {
          "default.clock.rate" = gm.sampleRate;
          "default.clock.quantum" = gm.quantum;
          "default.clock.min-quantum" = gm.minQuantum;
          "default.clock.max-quantum" = gm.maxQuantum;
        };
      };
    };

    security.rtkit.enable = lib.mkDefault true;

    environment.systemPackages = [ helper ]
      ++ lib.optional cfg.desktopEntries desktop
      ++ packages;

    environment.sessionVariables.LV2_PATH = lv2Path;
  };
}
