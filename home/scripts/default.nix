{ config, pkgs, lib, theme ? { }, features ? { }, osConfig ? { }, ... }:

let
  p = theme; # Shorthand for palette

  # Helper scripts directory
  scriptsDir = ".config/hypr/scripts";

  # dGPU offload target, in the pci-DDDD_BB_DD_F form Mesa's DRI_PRIME wants.
  # Same transform as configuration.nix's programs.steam extraEnv, so the two
  # opt-in routes cannot disagree about which device they mean.
  platform = osConfig.custom.platform or { };
  hasDgpu = (platform.gpu or "amd") == "amd" && (platform.hasDgpu or false)
    && (platform.dgpuPciId or "0000:03:00.0") != null;
  dgpuPrime = "pci-" + lib.replaceStrings [ ":" "." ] [ "_" "_" ]
    (platform.dgpuPciId or "0000:03:00.0");

in
{
  # ════════════════════════════════════════════════════════════════════════════
  # Screenshot Script
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/screenshot.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      
      OUTPUT="$HOME/Pictures/Screenshots/$(date +%Y%m%d_%H%M%S).png"
      
      case "''${1:-screen}" in
        screen)
          grim "$OUTPUT" && notify-send "Screenshot" "Saved to $OUTPUT"
          ;;
        region)
          grim -g "$(slurp)" "$OUTPUT" && notify-send "Screenshot" "Saved to $OUTPUT"
          ;;
        window)
          grim -g "$(hyprctl -j activewindow | jq -r '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')" "$OUTPUT" && \
            notify-send "Screenshot" "Saved to $OUTPUT"
          ;;
        region-edit)
          grim -g "$(slurp)" - | swappy -f - -o "$OUTPUT"
          ;;
        *)
          echo "Usage: $0 {screen|region|window|region-edit}"
          exit 1
          ;;
      esac
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Volume Control Script
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/volume.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      
      case "''${1:-}" in
        up)
          wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+
          ;;
        down)
          wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
          ;;
        mute)
          wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
          ;;
        *)
          echo "Usage: $0 {up|down|mute}"
          exit 1
          ;;
      esac
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Brightness Control Script
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/brightness.sh" = lib.mkIf (features.hasBacklight or false) {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      
      case "''${1:-}" in
        up)
          brightnessctl set 5%+
          ;;
        down)
          brightnessctl set 5%-
          ;;
        *)
          echo "Usage: $0 {up|down}"
          exit 1
          ;;
      esac
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Lid Event Handler
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/lid.sh" = lib.mkIf (features.hasBattery or false) {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -u

      # desc: (EDID-based), not a connector name: eDP-N numbering can shift
      # across kernel/driver updates and Hyprland no-ops unmatched names.
      # Prefer resolving the BOE panel live from `hyprctl monitors all` (which
      # lists disabled outputs too); the literal desc: is the documented
      # fallback for this board's panel, kept in one place.
      internal_display=$(hyprctl monitors all -j 2>/dev/null \
        | jq -r '.[] | select(.make == "BOE") | "desc:\(.description)"' \
        | head -n1)
      [[ -n "$internal_display" ]] || internal_display="desc:BOE 0x0BC9"

      # Only disable internal display if external monitor is connected
      case "''${1:-}" in
        close)
          # Check if we have more than one monitor before disabling
          if hyprctl monitors -j 2>/dev/null | jq -e 'length > 1' >/dev/null 2>&1; then
            hyprctl keyword monitor "$internal_display,disable" 2>/dev/null || true
          fi
          ;;
        open)
          hyprctl keyword monitor "$internal_display,preferred,auto,1" 2>/dev/null || true
          ;;
        *)
          echo "Usage: $0 {close|open}"
          exit 1
          ;;
      esac
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # System Monitor Script
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/sysinfo.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -u
      
      # Colors (theme-aware)
      CYAN=$'\033[38;2;0;245;212m'
      GREEN=$'\033[38;2;57;255;20m'
      YELLOW=$'\033[38;2;255;232;20m'
      WHITE=$'\033[38;2;255;255;255m'
      DIM=$'\033[38;2;128;128;128m'
      RESET=$'\033[0m'
      
      echo "''${CYAN}╔════════════════════════════════════╗''${RESET}"
      echo "''${CYAN}║''${RESET}  ''${WHITE}System Information''${RESET}                ''${CYAN}║''${RESET}"
      echo "''${CYAN}╚════════════════════════════════════╝''${RESET}"
      echo ""
      
      # CPU
      echo "''${CYAN}┌─ CPU ──────────────────────────────┐''${RESET}"
      echo "  ''${WHITE}$(lscpu | grep 'Model name' | cut -d: -f2 | xargs)''${RESET}"
      echo "  ''${GREEN}$(nproc) cores''${RESET}"
      echo "''${CYAN}└────────────────────────────────────┘''${RESET}"
      echo ""
      
      # Memory
      echo "''${CYAN}┌─ MEMORY ───────────────────────────┐''${RESET}"
      free -h | awk 'NR==2{printf "  ''${WHITE}Total: %s  Used: %s  Free: %s''${RESET}\n", $2,$3,$4}'
      echo "''${CYAN}└────────────────────────────────────┘''${RESET}"
      echo ""
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Theme Switcher Script (runtime theme switching)
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/theme-switch.sh" = {
    executable = true;
    source = ./theme-switch.sh;
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Keybind Help Script
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/keybind-help.sh" = {
    executable = true;
    source = ./keybind-help.sh;
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Caffeine — idle-inhibit toggle (on PATH for the Super+F10 bind + waybar)
  # ════════════════════════════════════════════════════════════════════════════
  home.file.".local/bin/caffeine" = {
    executable = true;
    source = ./caffeine.sh;
  };

  home.file.".local/bin/clip-filter" = {
    executable = true;
    source = ./clip-filter.sh;
  };

  home.file.".local/bin/clipboard-picker" = {
    executable = true;
    source = ./clipboard-picker.sh;
  };

  home.file.".local/bin/scale-cycle" = {
    executable = true;
    source = ./scale-cycle.sh;
  };

  # ════════════════════════════════════════════════════════════════════════════
  # dgpu-run — opt-in dGPU offload for a single command.
  #
  # There is deliberately no session-wide DRI_PRIME (see the GPU targeting
  # comment at the top of home/hyprland/default.nix): the panel hangs off the
  # iGPU, so routing everything to the dGPU makes every frame a cross-device
  # copy and keeps the dGPU from ever autosuspending. Browsers and other
  # low-VRAM apps therefore stay on the iGPU by default, and anything that
  # actually wants the RX 7700S asks for it here. Steam has its own equivalent
  # override in configuration.nix and does not need this.
  #
  #   dgpu-run blender
  #   dgpu-run glxinfo -B          # sanity: should report NAVI33
  #
  # Emitted only on hosts that have a dGPU — pointing DRI_PRIME at a PCI
  # address that does not exist is worse than not setting it at all.
  # ════════════════════════════════════════════════════════════════════════════
  home.file.".local/bin/dgpu-run" = lib.mkIf hasDgpu {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail

      if [[ $# -eq 0 || "$1" == "-h" || "$1" == "--help" ]]; then
        echo "usage: dgpu-run <command> [args...]" >&2
        echo "  runs <command> on the discrete GPU (${dgpuPrime})" >&2
        exit 2
      fi

      export DRI_PRIME="${dgpuPrime}"
      exec "$@"
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Idle suspend guard — load/temp-aware `systemctl suspend` for hypridle.
  # Keeps the machine from suspending into s2idle (fans down) mid-nix-build.
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/idle-suspend.sh" = {
    executable = true;
    source = ./idle-suspend.sh;
  };

  # Rebuild wrapper — pinned-by-default nixos-rebuild with resource caps.
  # Replaces the old shell aliases (rebuild / rebuild-test) with a script
  # that accepts --update, --test, --dry-run, --max-jobs, --cores.
  home.file.".local/bin/rebuild" = {
    source = ./rebuild.sh;
    executable = true;
  };

  # Panic/privacy mode + window-layout save/restore (on PATH for binds + UI).
  home.file.".local/bin/panic" = {
    executable = true;
    source = ./panic.sh;
  };
  home.file.".local/bin/persona-layout" = {
    executable = true;
    source = ./persona-layout.sh;
  };
  # Sibling of persona-layout, deliberately a separate tool: persona-layout only
  # MOVES windows that are already open (the persona app-set does the launching),
  # while hypr-session records argv/cwd/exe per pid and starts the programs again
  # after a reboot. Keeping them apart means neither can spawn the wrong thing.
  # Its `restore --dry-run` output is what the `hypr-session-tests` gate diffs
  # against home/scripts/testdata/hypr-session/*.expected.
  home.file.".local/bin/hypr-session" = {
    executable = true;
    source = ./hypr-session.sh;
  };
  home.file.".local/bin/dsp-latency" = {
    executable = true;
    source = ./dsp-latency.sh;
  };

  # DSP/audio cockpit engine: device switching, live latency, coprocessor arm.
  home.file.".local/bin/audio-dev" = {
    executable = true;
    source = ./audio-dev.sh;
  };
  home.file.".local/bin/dsp-quantum" = {
    executable = true;
    source = ./dsp-quantum.sh;
  };
  home.file.".local/bin/dsp-arm" = {
    executable = true;
    source = ./dsp-arm.sh;
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Screen Recording Script — gpu-screen-recorder, hardware accelerated
  # (Replaces the broken draft: `-w "$extra_args"` passed an EMPTY QUOTED
  # string as the window argument so recording never started, and save-replay
  # only sent a notification. This is the proven implementation from the
  # monolith: PID+mode tracking, SIGINT graceful stop, real SIGUSR1 replay.)
  # ════════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/record.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail

      DIR="$HOME/Videos/Recordings"
      REPLAY_DIR="$HOME/Videos/Replays"
      # $XDG_RUNTIME_DIR, not /tmp: a world-writable pidfile lets another user
      # plant a PID here and have us SIGINT/SIGUSR1 an innocent process (or
      # hit a recycled PID).
      PIDFILE="''${XDG_RUNTIME_DIR:-/tmp}/gpu-recorder.pid"
      MODEFILE="''${XDG_RUNTIME_DIR:-/tmp}/gpu-recorder.mode"
      REPLAY_DURATION=60  # seconds

      mkdir -p "$DIR" "$REPLAY_DIR"

      notify() {
        notify-send -t 3000 -i camera-video "󰑋  Recording" "$1" 2>/dev/null || true
      }

      error_notify() {
        notify-send -t 3000 -u critical "󰑋  Recording" "Failed: $1" 2>/dev/null || true
      }

      is_recording() {
        [[ -f "$PIDFILE" ]] || return 1
        local pid
        pid=$(cat "$PIDFILE") || return 1
        [[ "$pid" =~ ^[0-9]+$ ]] || return 1
        # Verify the pid is actually gpu-screen-recorder: PIDs get recycled,
        # and SIGUSR1/SIGINT to a wrong process is not a benign mistake.
        [[ -d "/proc/$pid" ]] || return 1
        [[ "$(cat "/proc/$pid/comm" 2>/dev/null)" == gpu-screen-recor* ]]
      }

      get_mode() {
        [[ -f "$MODEFILE" ]] && cat "$MODEFILE" || echo "none"
      }

      stop_recording() {
        if is_recording; then
          local pid=$(cat "$PIDFILE")
          local mode=$(get_mode)

          # SIGINT = graceful stop (gpu-screen-recorder finalizes on SIGINT)
          kill -INT "$pid" 2>/dev/null || true

          for i in {1..30}; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
          done

          rm -f "$PIDFILE" "$MODEFILE"

          if [[ "$mode" == "record" ]]; then
            notify "Recording saved to Videos/Recordings"
          fi
          return 0
        fi
        return 1
      }

      start_recording() {
        local output="$DIR/$(date +'%Y-%m-%d_%H%M%S').mp4"

        gpu-screen-recorder \
          -w screen \
          -f 60 \
          -a default_output \
          -c mp4 \
          -q very_high \
          -o "$output" &

        local pid=$!
        echo "$pid" > "$PIDFILE"
        echo "record" > "$MODEFILE"
        notify "Recording started (Super+R to stop)"
      }

      start_region_recording() {
        local selection
        selection=$(slurp -d 2>/dev/null) || { error_notify "Selection cancelled"; exit 0; }

        local output="$DIR/region_$(date +'%Y-%m-%d_%H%M%S').mp4"

        gpu-screen-recorder \
          -w screen \
          -s "$selection" \
          -f 60 \
          -a default_output \
          -c mp4 \
          -q very_high \
          -o "$output" &

        local pid=$!
        echo "$pid" > "$PIDFILE"
        echo "record" > "$MODEFILE"
        notify "Region recording started"
      }

      start_replay_buffer() {
        # Continuously records the last N seconds; SIGUSR1 dumps the buffer.
        gpu-screen-recorder \
          -w screen \
          -f 60 \
          -a default_output \
          -c mp4 \
          -q very_high \
          -r "$REPLAY_DURATION" \
          -o "$REPLAY_DIR" &

        local pid=$!
        echo "$pid" > "$PIDFILE"
        echo "replay" > "$MODEFILE"
        notify "Replay buffer active (''${REPLAY_DURATION}s)"
      }

      save_replay() {
        if is_recording && [[ "$(get_mode)" == "replay" ]]; then
          local pid=$(cat "$PIDFILE")
          kill -USR1 "$pid" 2>/dev/null
          notify "Replay saved to Videos/Replays"
        else
          error_notify "No replay buffer active"
        fi
      }

      # Waybar status output (JSON)
      output_status() {
        if is_recording; then
          local mode=$(get_mode)
          if [[ "$mode" == "record" ]]; then
            echo '{"text": "󰑋 REC", "class": "recording", "tooltip": "Recording active\nClick: Stop | Right: Save Replay"}'
          else
            echo '{"text": "󰃽 REPLAY", "class": "replay", "tooltip": "Replay buffer active ('"$REPLAY_DURATION"'s)\nClick: Stop | Right: Save Replay"}'
          fi
        else
          echo '{"text": "", "class": "idle", "tooltip": "Screen Recording\nClick: Start | Middle: Replay Mode"}'
        fi
      }

      case "''${1:-status}" in
        toggle)
          if is_recording; then
            stop_recording
          else
            start_recording
          fi
          ;;
        region)
          stop_recording 2>/dev/null || true
          start_region_recording
          ;;
        replay-toggle)
          if is_recording; then
            stop_recording
          else
            start_replay_buffer
          fi
          ;;
        save-replay)
          save_replay
          ;;
        stop)
          stop_recording || error_notify "Not recording"
          ;;
        status)
          output_status
          ;;
        *)
          echo "Usage: $0 {toggle|region|replay-toggle|save-replay|stop|status}"
          exit 1
          ;;
      esac
    '';
  };

  # ══════════════════════════════════════════════════════════════════════════
  # Gamemode Toggle Script (for gaming performance optimization)
  # ══════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/gamemode.sh" = lib.mkIf (features.enableGaming or false) {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      # DeMoD Gamemode Toggle - Optimizes system for gaming
      set -u

      STATEFILE="''${XDG_RUNTIME_DIR:-/tmp}/demod-gamemode-active"
      
      notify() {
        notify-send -t 3000 -i applications-games "$1" "$2" 2>/dev/null || true
      }
      
      gamemode_on() {
        if command -v gamemoded &>/dev/null; then
          gamemoded -r 2>/dev/null || true
          gamemoded -d 2>/dev/null &
        fi
        
        # NOTE: no misc:vrr / misc:vfr here. vrr is deliberately 0 in
        # home/hyprland/default.nix (Framework 16 BOE panel flickers stale
        # buffers below the LFC floor; fullscreen games are exactly where it
        # bites). Forcing vrr=2/vfr flips re-introduced that freeze/flicker.
        if ! hyprctl --batch "\
          keyword animations:enabled 0; \
          keyword decoration:blur:enabled 0; \
          keyword decoration:shadow:enabled 0; \
          keyword decoration:dim_inactive 0; \
          keyword general:gaps_in 0; \
          keyword general:gaps_out 0; \
          keyword general:border_size 1"; then
          notify "Game Mode FAILED" "Hyprland did not accept the batch — not claiming ON"
          exit 1
        fi

        touch "$STATEFILE"
        notify "Game Mode ON" "Animations disabled, gaps removed"
      }
      
      gamemode_off() {
        if command -v gamemoded &>/dev/null; then
          gamemoded -r 2>/dev/null || true
        fi
        
        # vrr/vfr are NOT touched (see gamemode_on): leave them at the
        # deliberately-fixed misc:vrr=0 / vfr=true from hyprland settings.
        if ! hyprctl --batch "\
          keyword animations:enabled 1; \
          keyword decoration:blur:enabled 1; \
          keyword decoration:blur:size 8; \
          keyword decoration:blur:passes 3; \
          keyword decoration:shadow:enabled 1; \
          keyword decoration:dim_inactive 1; \
          keyword decoration:dim_strength 0.08; \
          keyword general:gaps_in 5; \
          keyword general:gaps_out 10; \
          keyword general:border_size 2"; then
          notify "Game Mode restore FAILED" "Hyprland did not accept the batch"
          exit 1
        fi

        rm -f "$STATEFILE"
        notify "Game Mode OFF" "Desktop effects restored"
      }
      
      gamemode_status() {
        if [[ -f "$STATEFILE" ]]; then
          echo '{"text": "ON", "class": "active", "tooltip": "Game Mode Active\nClick to disable"}'
        else
          echo '{"text": "", "class": "inactive", "tooltip": "Game Mode\nClick to enable"}'
        fi
      }
      
      case "''${1:-toggle}" in
        on)     gamemode_on ;;
        off)    gamemode_off ;;
        toggle)
          if [[ -f "$STATEFILE" ]]; then
            gamemode_off
          else
            gamemode_on
          fi
          ;;
        status) gamemode_status ;;
        *)
          echo "Usage: $0 {on|off|toggle|status}"
          exit 1
          ;;
      esac
    '';
  };

  # ══════════════════════════════════════════════════════════════════════════
  # Toggle Clamshell Mode Script
  # ══════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/toggle_clamshell.sh" = lib.mkIf (features.hasBattery or false) {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -u

      # desc: rather than a connector name; resolve the panel live when
      # possible (see lid.sh for why), with the board-known desc as fallback.
      internal_display=$(hyprctl monitors all -j 2>/dev/null \
        | jq -r '.[] | select(.make == "BOE") | "desc:\(.description)"' \
        | head -n1)
      [[ -n "$internal_display" ]] || internal_display="desc:BOE 0x0BC9"

      if ! hyprctl monitors -j 2>/dev/null | jq -e '.[] | select(.name | test("^(DP|HDMI)"))' >/dev/null 2>&1; then
        notify-send -u warning -i dialog-warning "Clamshell" "No external monitor detected" 2>/dev/null || true
        exit 1
      fi

      if hyprctl monitors -j 2>/dev/null | jq -e '.[] | select(.name | test("^eDP"))' >/dev/null 2>&1; then
        hyprctl keyword monitor "$internal_display,disable" 2>/dev/null && \
          notify-send "Clamshell" "Laptop screen disabled" 2>/dev/null || true
      else
        hyprctl keyword monitor "$internal_display,preferred,auto,1" 2>/dev/null && \
          notify-send "Clamshell" "Laptop screen enabled" 2>/dev/null || true
      fi
    '';
  };

  # ══════════════════════════════════════════════════════════════════════════
  # Resolution Cycle Script — cycle through common resolutions per monitor
  # ══════════════════════════════════════════════════════════════════════════
  home.file."${scriptsDir}/resolution-cycle.sh" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail

      # Focused monitor (not .[0] — with an external attached, index 0 may not
      # be what you're looking at) and preserve its position/scale: writing a
      # bare `0x0` collapses a multi-monitor layout.
      monjson=$(hyprctl monitors -j | jq '.[] | select(.focused==true)')
      [[ -n "$monjson" ]] || monjson=$(hyprctl monitors -j | jq '.[0]')
      monitor=$(jq -r '.name' <<<"$monjson")
      pos=$(jq -r '"\(.x)x\(.y)"' <<<"$monjson")
      scale=$(jq -r '.scale' <<<"$monjson")
      current_w=$(jq -r '.width' <<<"$monjson")
      current_h=$(jq -r '.height' <<<"$monjson")
      current_res="''${current_w}x''${current_h}"

      # Resolution presets per monitor type (width x height only, refresh handled separately)
      if [[ "$monitor" == eDP* ]]; then
        # Laptop: native then common lower res
        presets=("2560x1600" "1920x1200" "1680x1050" "1280x800")
        refreshes=("165" "165" "60" "60")
      else
        # Desktop/external: native then common lower res
        presets=("2560x1440" "1920x1080" "1680x1050" "1280x720")
        refreshes=("165" "165" "60" "60")
      fi

      # Find current position and advance to next
      next_idx=0
      for i in "''${!presets[@]}"; do
        if [[ "''${presets[$i]}" == "$current_res" ]]; then
          next_idx=$(( (i + 1) % ''${#presets[@]} ))
          break
        fi
      done

      next_res="''${presets[$next_idx]}@''${refreshes[$next_idx]}"

      # Apply
      hyprctl keyword monitor "$monitor, $next_res, $pos, $scale"
      notify-send -t 2000 "Resolution" "$monitor → $next_res"
    '';
  };

  # ══════════════════════════════════════════════════════════════════════════
  # Thermal Status Script
  # ══════════════════════════════════════════════════════════════════════════
  home.file.".local/bin/thermal-status" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      CYAN=$'\033[38;2;0;245;212m'
      VIOLET=$'\033[38;2;139;92;246m'
      GREEN=$'\033[38;2;57;255;20m'
      YELLOW=$'\033[38;2;255;232;20m'
      RED=$'\033[38;2;255;59;92m'
      WHITE=$'\033[38;2;255;255;255m'
      DIM=$'\033[38;2;128;128;128m'
      RESET=$'\033[0m'
      
      echo ""
      echo "''${CYAN}  ╔══════════════════════════════════════╗''${RESET}"
      echo "''${CYAN}  ║''${RESET}  ''${VIOLET}󱃂''${RESET}  ''${WHITE}THERMAL STATUS''${RESET}                  ''${CYAN}║''${RESET}"
      echo "''${CYAN}  ╚══════════════════════════════════════╝''${RESET}"
      echo ""
      
      echo "  ''${CYAN}┌─ TEMPERATURES ─────────────────────┐''${RESET}"
      if command -v sensors &>/dev/null; then
        sensors 2>/dev/null | grep -E "(Tctl|Tdie|Core|edge|junction)" | head -8 | while read line; do
          temp=$(echo "$line" | grep -oP '\+\d+' | head -1 | tr -d '+')
          if [[ -n "$temp" ]]; then
            if [[ $temp -ge 80 ]]; then
              echo "  ''${RED}󰈸''${RESET}  ''${WHITE}$line''${RESET}"
            elif [[ $temp -ge 60 ]]; then
              echo "  ''${YELLOW}󰔏''${RESET}  ''${WHITE}$line''${RESET}"
            else
              echo "  ''${GREEN}󱃃''${RESET}  ''${WHITE}$line''${RESET}"
            fi
          else
            echo "  ''${CYAN}󰔏''${RESET}  ''${WHITE}$line''${RESET}"
          fi
        done
      else
        echo "  ''${DIM}  sensors not found''${RESET}"
      fi
      echo "  ''${CYAN}└────────────────────────────────────┘''${RESET}"
      
      echo ""
      echo "  ''${CYAN}┌─ FANS ─────────────────────────────┐''${RESET}"
      fan_found=false
      for hwmon in /sys/class/hwmon/hwmon*; do
        for fan in "$hwmon"/fan*_input; do
          [[ -f "$fan" ]] || continue
          fan_found=true
          rpm=$(cat "$fan" 2>/dev/null || echo 0)
          name=$(cat "$hwmon/name" 2>/dev/null || echo "Fan")
          if [[ $rpm -gt 0 ]]; then
            echo "  ''${GREEN}󰈐''${RESET}  ''${WHITE}$name:''${RESET} ''${GREEN}$rpm RPM''${RESET}"
          else
            echo "  ''${DIM}󰈐  $name: OFF''${RESET}"
          fi
        done
      done
      [[ "$fan_found" == "false" ]] && echo "  ''${DIM}  No fans detected''${RESET}"
      echo "  ''${CYAN}└────────────────────────────────────┘''${RESET}"
      
      echo ""
      echo "  ''${CYAN}┌─ POWER ────────────────────────────┐''${RESET}"
      if [[ -f /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor ]]; then
        gov=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)
        echo "  ''${YELLOW}󰓅''${RESET}  ''${WHITE}CPU Governor:''${RESET} ''${GREEN}$gov''${RESET}"
      fi
      if [[ -f /sys/class/drm/card0/device/power_dpm_force_performance_level ]]; then
        level=$(cat /sys/class/drm/card0/device/power_dpm_force_performance_level 2>/dev/null)
        echo "  ''${YELLOW}󰾆''${RESET}  ''${WHITE}GPU Power:''${RESET} ''${GREEN}$level''${RESET}"
      fi
      echo "  ''${CYAN}└────────────────────────────────────┘''${RESET}"
      echo ""
    '';
  };

  # Create demod config directory and theme.json (runtime theme switching support)
  # (The theme.json entry below creates the parent dir; a bare
  # home.file.".config/demod".recursive without a source is invalid.)
  # force = true: theme-switch.sh `cp`s the active palette.json onto this path;
  # without it a live-switched copy silently survives the next HM activation.
  home.file.".config/demod/theme.json" = {
    force = true;
    text = ''
      {
        "name": "${p.name}",
        "bg": "${p.bg}",
        "surface": "${p.surface}",
        "border": "${p.border}",
        "borderFocus": "${p.borderFocus}",
        "accent": "${p.accent}",
        "text": "${p.text}",
        "textDim": "${p.textDim}",
        "success": "${p.success}",
        "warning": "${p.warning}",
        "error": "${p.error}",
        "info": "${p.info}",
        "purple": "${p.purple}",
        "pink": "${p.pink}"
      }
    '';
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Repo update notifier — quiet, deduped check for new commits on
  # origin/main (see home/scripts/repo-update-check.sh for the "non-annoying"
  # design: at most one low-urgency notification per new remote SHA, plus a
  # cheap --quiet mode for the waybar badge that never touches the network).
  # ════════════════════════════════════════════════════════════════════════════
  home.file.".local/bin/repo-update-check" = {
    executable = true;
    source = ./repo-update-check.sh;
  };

  # ══════════════════════════════════════════════════════════════════════
  # xbox-binds — turn an Xbox pad's buttons into desktop key events.
  #
  # Passive uinput translator (games keep the pad; the desktop also sees
  # key/mouse events). Toggled from Super+F7 / the waybar module; the
  # daemon auto-exits when the pad disconnects. The script itself is
  # home/scripts/xbox-binds.py; this wrapper puts the evdev python package
  # on its interpreter path. Gaming-gated: the pads only exist where
  # custom.gamepadBluetooth is on (it follows custom.steam.enable).
  #
  # /dev/uinput access comes from 60-steam-input.rules' TAG+="uaccess"
  # (hardware.steam-hardware.enable in configuration.nix), NOT from the
  # `input` group — configuration.nix deliberately keeps the user out of
  # it, and this must not change that.
  # ══════════════════════════════════════════════════════════════════════
  home.file.".local/bin/xbox-binds" = lib.mkIf (features.enableGaming or false) {
    executable = true;
    source = pkgs.writers.writePython3Bin "xbox-binds"
      {
        libraries = [ pkgs.python3Packages.evdev ];
        doCheck = false;
      }
      (builtins.readFile ./xbox-binds.py);
  };

  systemd.user.services.repo-update-check = {
    Unit.Description = "Check origin/main for new commits";
    Service = {
      Type = "oneshot";
      ExecStart = "%h/.local/bin/repo-update-check";
    };
  };

  systemd.user.timers.repo-update-check = {
    Unit.Description = "Periodic origin/main update check";
    Timer = {
      OnStartupSec = "5m";
      OnUnitActiveSec = "30m";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
