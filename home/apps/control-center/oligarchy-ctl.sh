#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# oligarchy-ctl — shared action dispatcher for the Oligarchy control center.
# Front-ends (oligarchy-menu / oligarchy-control) call:
#   oligarchy-ctl status            # live status header
#   oligarchy-ctl cats              # "id|Label" per category
#   oligarchy-ctl items <category>  # "id|Label" per action
#   oligarchy-ctl run <action-id>   # execute an action
# Kept deliberately dependency-light; system tools (ai-stack, dcf, hydramesh, dsp-*,
# hyprctl, powerprofilesctl, nmtui, wlogout, hyprlock) are resolved from PATH.
# ─────────────────────────────────────────────────────────────────────────────
set -uo pipefail

FLAKE_DIR="${OLIGARCHY_FLAKE_DIR:-/etc/nixos}"
HOST="${OLIGARCHY_HOST:-nixos}"
# OLIGARCHY_REBUILD_FLAGS: extra nixos-rebuild flags (e.g. "--impure"). Uses
# ${VAR=default} (no colon) deliberately: that form substitutes only when the
# variable is UNSET, so a pure host's OLIGARCHY_REBUILD_FLAGS="" (see
# hosts/asher/default.nix) is preserved as empty rather than having --impure
# re-added by a ${VAR:=default}. Looks like a typo; it is not.
: "${OLIGARCHY_REBUILD_FLAGS=--impure}"
# LOCAL_FILE is machine-mutable state: set_local() below wholesale-overwrites
# it on every kernel-*/gpu-*/persona-* action. Its LOCATION therefore has to
# be somewhere pure evaluation can read, or a persona switch becomes a
# silent no-op the moment the target host builds purely (see
# configuration.nix's local-override import) — the same failure this
# variable exists to dodge, just relocated to a different subsystem.
# OLIGARCHY_STATE_NIX lets a pure host (nixos-asher) point this at
# hosts/asher/state.nix, which is imported by a RELATIVE path and so
# resolves against the flake's own copied source tree — answerable under
# pure eval, unlike an absolute $HOME path. No other host wires this
# variable, so the default stays $HOME/.config/oligarchy/state.nix, which
# remains readable only via --impure.
LOCAL_FILE="${OLIGARCHY_STATE_NIX:-$HOME/.config/oligarchy/state.nix}"
STATE="$HOME/.config/oligarchy/state.json"
TERM_CMD="${TERMINAL:-kitty}"
# The SYSTEM terminal (custom.terminal.system, modules/terminal/). Admin
# actions -- the security sweeps, the repo update checks -- pop this one
# instead of $TERMINAL, and it carries its own --hold so the press-any-key
# pause stops being open-coded at each call site. The ABSOLUTE path is
# deliberate: this script is also driven by modules/hypr-controller's
# hypr_bridge.py, a daemon with neither $TERMINAL nor a login PATH.
SYS_TERM="${OLIGARCHY_SYSTEM_TERM:-/run/current-system/sw/bin/oligarchy-system-term}"

mkdir -p "$(dirname "$STATE")"
[ -f "$STATE" ] || echo '{}' > "$STATE"

note() {
  if command -v notify-send >/dev/null 2>&1; then notify-send "⌁ Oligarchy" "$1"; else echo "$1"; fi
}

# Run a command so its output is visible: inline when we are in a terminal
# (the TUI), otherwise pop a terminal window (the Wofi front-end).
visible() {
  if [ -t 1 ]; then
    "$@"; echo; read -rn1 -p "— done, press any key —"; echo
  else
    setsid -f "$TERM_CMD" -e bash -c '"$@"; echo; read -rn1 -p "press any key"' _ "$@" >/dev/null 2>&1
  fi
}

# Open a long-running interactive command in its own terminal.
in_term() { setsid -f "$TERM_CMD" -e "$@" >/dev/null 2>&1; }

# visible(), but in the SYSTEM terminal. Falls back to visible() when the
# wrapper is not on disk -- running this script straight out of a checkout,
# before the generation that installs it has been switched to, must not
# silently open nothing.
visible_system() {
  if [ -t 1 ]; then
    "$@"; echo; read -rn1 -p "— done, press any key —"; echo
  elif [ -x "$SYS_TERM" ]; then
    setsid -f "$SYS_TERM" --class oligarchy-system --hold -- "$@" >/dev/null 2>&1
  else
    visible "$@"
  fi
}

status() {
  echo "Kernel : $(uname -r)"
  echo "Host   : $HOST"
  echo "Persona: $(cat /etc/oligarchy/persona 2>/dev/null || echo minimal)"
  if command -v powerprofilesctl >/dev/null 2>&1; then
    echo "Power  : $(powerprofilesctl get 2>/dev/null || echo n/a)"
  fi
  if command -v dcf >/dev/null 2>&1; then
    echo "DCF    : $(dcf status 2>/dev/null | head -n1 || echo 'dcf CLI ready')"
  elif command -v hydramesh >/dev/null 2>&1; then
    echo "DCF    : $(hydramesh status 2>/dev/null | head -n1 || echo 'hydramesh CLI ready')"
  fi
  if command -v ai-stack >/dev/null 2>&1; then
    echo "AI     : $(ai-stack status 2>/dev/null | head -n1)"
  fi
  if command -v oligarchy-security >/dev/null 2>&1; then
    echo "Sec    : $(oligarchy-security status --oneline 2>/dev/null || echo n/a)"
  fi
}

cats() {
  # Category ids and their item groupings (items() below) are untouched —
  # only display labels changed, to align with Omarchy's Style/Setup naming
  # for the same concepts (theme+wallpaper picking / persona+default picking).
  cat <<'EOF'
appearance|🎨 Style
ai|🧠 AI Stack
dsp|🎛 Audio / DSP
dcf|🛰 DCF Fabric
network|🌐 Network
security|🛡 Security
power|⚡ Power
persona|🎚 Setup
rig|🎸 DSP Rig
system|⚙ System & Kernel
tv|📺 Theater
EOF
}

items() {
  case "$1" in
    appearance)
      local cur id name mark
      cur="$("$HOME/.config/hypr/scripts/theme-switch.sh" current 2>/dev/null || echo "")"
      if [[ -f "$HOME/.config/oligarchy/themes/manifest.json" ]]; then
        jq -r '.[] | [.id,.name] | @tsv' "$HOME/.config/oligarchy/themes/manifest.json" |
        while IFS=$'\t' read -r id name; do
          mark=""
          [[ "$id" == "$cur" ]] && mark=" ✓"
          printf 'theme-set:%s|%s%s\n' "$id" "$name" "$mark"
        done
      else
        echo "theme-next|Themes not rendered (home-manager switch first)"
      fi
      cat <<'EOF'
theme-next|Next theme
anim-toggle|Toggle animations
blur-toggle|Toggle blur
EOF
      ;;
    ai)
      cat <<'EOF'
ai-status|AI status
ai-start|Start AI stack
ai-stop|Stop AI stack
ai-pull|Pull a model…
EOF
      command -v oligarchy-forge >/dev/null 2>&1 && \
        echo "forge-agent|🤖 Launch coding agent (${OLIGARCHY_FORGE_AGENT:-claude})"
      ;;
    dsp) cat <<'EOF'
out-cycle|🔊 Output → next device
out-menu|🔊 Output → pick…
in-cycle|🎙 Input → next device
in-menu|🎙 Input → pick…
mute-out|Mute output
mute-mic|Mute mic
lat-up|Latency ↑
lat-down|Latency ↓
arm-dsp|Arm / disarm coprocessor
patchbay|Patchbay (qpwgraph)
helvum-open|Patchbay (helvum)
easyeffects-open|EasyEffects
dsp-status|DSP status
dsp-console|DSP console
dsp-netjack|Restart NETJACK
rt-check|Realtime check
dsp-bench|Benchmark DSP latency
EOF
      ;;
    persona)
      local active; active="$(cat /etc/oligarchy/persona 2>/dev/null || echo minimal)"
      echo "persona-menu|🎚 Switch persona… (current: $active)"
      cat <<'EOF'
persona-show|Current persona
persona-studio|Studio — DSP, lowest latency
persona-gaming|Gaming — FPS + gamemode
persona-dev|Dev — balanced, AI on
persona-battery|Battery — endurance
persona-minimal|Minimal — fresh-clone default, everything heavy off
persona-apps|Launch this persona's app set
layout-save|Save window layout
layout-restore|Restore window layout
EOF
      ;;
    rig)
      echo "rig-status|Current rig"
      if command -v dsp-rig >/dev/null 2>&1; then
        dsp-rig list 2>/dev/null | while read -r r; do echo "rig-$r|→ $r"; done
      else
        echo "rig-na|DSP rigs not enabled (set custom.dsp.enable)"
      fi
      ;;
    dcf) cat <<'EOF'
dcf-status|Mesh status
dcf-logs|Mesh logs
dcf-restart|Restart node
dcf-pull|Pull updates
EOF
      ;;
    network) cat <<'EOF'
net-tui|Network (nmtui)
net-edit|Connection editor
vpn-toggle|Windscribe VPN (toggle)
vpn-status|Windscribe VPN status
EOF
      ;;
    security) cat <<'EOF'
sec-status|Security status
sec-scan-quick|Scan now (quick)
sec-scan-full|Scan now (full)
sec-egress|Egress firewall status
sec-egress-resolve|Refresh egress allowlist
sec-events|Malware events log
sec-quarantine|Quarantine list
EOF
      ;;
    power) cat <<'EOF'
power-perf|Profile: performance
power-balanced|Profile: balanced
power-saver|Profile: power-saver
lock|Lock screen
logout|Power menu
EOF
      ;;
    system) cat <<'EOF'
sys-status|Show system status
warroom|War Room dashboard
kernel-zen|Kernel → zen
kernel-xanmod|Kernel → xanmod
kernel-latest|Kernel → latest
gpu-amd|GPU → amd
gpu-intel|GPU → intel
gpu-optimus|GPU → nvidia-optimus
rebuild-cmd|Copy rebuild command
repo-check|Check for repo updates now
repo-pull|Pull repo updates (fast-forward only)
EOF
      ;;
    tv) echo "tv-status|TV status (not yet implemented)" ;;
  esac
}

# Every action across every category, flattened into one searchable list —
# "action-id|Category · Action label" — for the front-ends' flat-search mode
# (Omarchy-style "type a few letters, hit enter" instead of two-level
# category→action navigation). The two-level browse stays available too.
all_items() {
  local cat_id cat_label
  cats | while IFS='|' read -r cat_id cat_label; do
    items "$cat_id" | while IFS='|' read -r act_id act_label; do
      [ -n "$act_id" ] && echo "$act_id|$cat_label · $act_label"
    done
  done
}

# One-shot persona picker: shows all 5 personas with the active one marked,
# switches with a single selection. Reuses apply_persona (below) via `run`
# so there is exactly one place persona-switch logic lives.
persona_menu() {
  local active choice
  active="$(cat /etc/oligarchy/persona 2>/dev/null || echo minimal)"
  picker() {
    local label id
    for id in studio gaming dev battery minimal; do
      label="$(items persona | awk -F'|' -v i="persona-$id" '$1==i{print $2}')"
      if [ "$id" = "$active" ]; then echo "✓ $label"; else echo "  $label"; fi
    done
  }
  if [ -t 0 ]; then
    choice="$(picker | fzf --prompt='persona ❯ ' --header="current: $active")"
  else
    choice="$(picker | wofi --dmenu -i -p "Persona (current: $active)")"
  fi
  [ -z "${choice:-}" ] && return 0
  case "$choice" in
    *Studio*)  run persona-studio ;;
    *Gaming*)  run persona-gaming ;;
    *Dev*)     run persona-dev ;;
    *Battery*) run persona-battery ;;
    *Minimal*) run persona-minimal ;;
  esac
}

rebuild_cmd_copy() {
  # --impure is conditional on the host, via OLIGARCHY_REBUILD_FLAGS (set
  # above). nixos-asher's session sets it to "" (hosts/asher/default.nix)
  # because its LOCAL_FILE/STATE_NIX resolve inside the flake source tree
  # and are answerable under pure eval. Every other host still defaults to
  # --impure because LOCAL_FILE/STATE there live outside the repo (see the
  # LOCAL_FILE comment above) and checking whether that ambient path exists
  # is exactly what pure evaluation disallows. The ${VAR:+...} expansion
  # drops the flag entirely when OLIGARCHY_REBUILD_FLAGS is the empty
  # string, rather than leaving a stray trailing space in the copied command.
  local cmd="sudo nixos-rebuild switch --flake $FLAKE_DIR#$HOST${OLIGARCHY_REBUILD_FLAGS:+ $OLIGARCHY_REBUILD_FLAGS}"
  if command -v wl-copy >/dev/null 2>&1; then printf '%s' "$cmd" | wl-copy; fi
  note "Rebuild command copied: $cmd"
}

# Build the Nix override fragment from whatever keys are set in $STATE. Only keys
# the user explicitly changed appear, so persona/kernel/gpu choices don't clobber
# each other or the per-host platform settings.
build_fragment() {
  local frag="{ " v
  v="$(jq -r '.kernel  // empty' "$STATE")"; [ -n "$v" ] && frag+="custom.kernel.variant = \"$v\"; "
  v="$(jq -r '.gpu     // empty' "$STATE")"; [ -n "$v" ] && frag+="custom.platform.gpu = \"$v\"; "
  v="$(jq -r '.persona // empty' "$STATE")"; [ -n "$v" ] && frag+="custom.persona.active = \"$v\"; "
  frag+="}"
  printf '%s' "$frag"
}

# Persist a choice (kernel/gpu/persona) and regenerate the local override
# fragment. On the default host LOCAL_FILE lives outside the repo
# (~/.config/oligarchy/state.nix), so unlike the old in-repo
# oligarchy-local.nix this never needs `git add` — it's picked up by
# configuration.nix's builtins.pathExists import as-is. On nixos-asher
# OLIGARCHY_STATE_NIX redirects it to hosts/asher/state.nix instead, which
# IS tracked, so a persona switch there does show up in `git status`.
set_local() { # $1=key $2=value
  local tmp frag
  tmp="$(mktemp)"
  jq --arg k "$1" --arg v "$2" '.[$k]=$v' "$STATE" > "$tmp" && mv "$tmp" "$STATE"
  frag="$(build_fragment)"
  # set -uo pipefail has no -e, so a failed write here (root-owned dir,
  # read-only fs, ...) would otherwise fall straight through to the note()
  # below and report success. Check both steps explicitly.
  if ! mkdir -p "$(dirname "$LOCAL_FILE")" || ! printf '%s\n' "$frag" > "$LOCAL_FILE"; then
    note "Failed to write $LOCAL_FILE — $1=$2 was NOT persisted (check permissions / filesystem)."
    return 1
  fi
  note "Set $1=$2 → wrote $LOCAL_FILE. Rebuild to apply (command copied)."
  rebuild_cmd_copy
}

hypr_toggle() { # toggle a boolean hyprctl option
  if ! command -v hyprctl >/dev/null 2>&1; then note "hyprctl unavailable (not a Hyprland session)"; return 0; fi
  local opt="$1" cur
  cur="$(hyprctl getoption "$opt" -j 2>/dev/null | jq -r '.int // 0')"
  if [ "$cur" = "1" ]; then hyprctl keyword "$opt" 0 >/dev/null; note "$opt → off"; else hyprctl keyword "$opt" 1 >/dev/null; note "$opt → on"; fi
}

ai_pull() {
  local m=""
  if [ -t 0 ]; then
    read -rp "Model to pull: " m
  elif command -v wofi >/dev/null 2>&1; then
    m="$(printf '' | wofi --dmenu -p 'Model to pull')"
  fi
  [ -n "${m:-}" ] && visible ai-stack pull "$m"
}

# Switch persona: apply the runtime bits instantly (power, animations, live audio
# quantum), then write custom.persona.active to state.nix for the
# build-time bits (kernel/DSP/AI/gamemode) and surface the rebuild command.
apply_persona() { # $1=name $2=powerprofile $3=anims(0|1) $4=quantum
  command -v powerprofilesctl >/dev/null 2>&1 && powerprofilesctl set "$2" >/dev/null 2>&1 || true
  command -v hyprctl >/dev/null 2>&1 && hyprctl keyword animations:enabled "$3" >/dev/null 2>&1 || true
  command -v pw-metadata >/dev/null 2>&1 && pw-metadata -n settings 0 clock.force-quantum "$4" >/dev/null 2>&1 || true
  set_local persona "$1"
  note "Persona → $1 (runtime applied; rebuild for kernel/DSP/AI/gamemode)."
}

# Launch the active persona's app set (/etc/oligarchy/persona-apps/<name>:
# "workspace|command" lines) onto their workspaces.
launch_persona_apps() {
  local active f ws cmd
  active="$(cat /etc/oligarchy/persona 2>/dev/null || echo minimal)"
  f="/etc/oligarchy/persona-apps/$active"
  [ -r "$f" ] || { note "no app set for $active"; return 0; }
  while IFS='|' read -r ws cmd; do
    [ -n "${cmd:-}" ] && hyprctl dispatch exec "[workspace $ws silent] $cmd" >/dev/null 2>&1 || true
  done < "$f"
  note "launched the $active app set"
}

run() {
  case "$1" in
    theme-set:*)
      "$HOME/.config/hypr/scripts/theme-switch.sh" set "${1#theme-set:}"
      ;;
    theme-next)     "$HOME/.config/hypr/scripts/theme-switch.sh" toggle ;;
    anim-toggle)    hypr_toggle animations:enabled ;;
    blur-toggle)    hypr_toggle decoration:blur:enabled ;;

    ai-status)      visible ai-stack status ;;
    ai-start)       visible ai-stack start ;;
    ai-stop)        visible ai-stack stop ;;
    ai-pull)        ai_pull ;;
    forge-agent)    in_term oligarchy-forge run -- "${OLIGARCHY_FORGE_AGENT:-claude}" ;;

    dsp-status)     visible dsp-status ;;
    dsp-console)    in_term dsp-console ;;
    dsp-netjack)    visible dsp-netjack-restart ;;
    rt-check)       visible rt-check ;;
    out-cycle)      audio-dev next sink ;;
    out-menu)       audio-dev menu sink ;;
    in-cycle)       audio-dev next source ;;
    in-menu)        audio-dev menu source ;;
    mute-out)       audio-dev mute sink ;;
    mute-mic)       audio-dev mute source ;;
    lat-up)         dsp-quantum up ;;
    lat-down)       dsp-quantum down ;;
    arm-dsp)        dsp-arm toggle ;;
    patchbay)         setsid -f qpwgraph >/dev/null 2>&1 & ;;
    helvum-open)      setsid -f helvum >/dev/null 2>&1 & ;;
    easyeffects-open) setsid -f easyeffects >/dev/null 2>&1 & ;;

    dcf-status)
      visible bash -c '
        if command -v dcf >/dev/null 2>&1; then
          dcf status
        elif command -v hydramesh >/dev/null 2>&1; then
          hydramesh status
        else
          echo "dcf/hydramesh CLI unavailable (set custom.hydramesh.enable = true)"
        fi
        echo "--- docker-dcf-sdk.service ---"
        systemctl is-active docker-dcf-sdk.service 2>/dev/null || echo "inactive"
      '
      ;;
    dcf-logs)       in_term journalctl -u docker-dcf-sdk.service -n 100 -f ;;
    dcf-restart)    visible sudo systemctl restart docker-dcf-sdk.service ;;
    dcf-pull)
      visible bash -c '
        if systemctl list-unit-files docker-dcf-sdk.service >/dev/null 2>&1 && command -v docker >/dev/null 2>&1; then
          docker pull alh477/dcf-rs:latest
        else
          echo "DCF community node container not enabled (set custom.dcfCommunityNode.enable = true)"
        fi
      '
      ;;
    dcf-control)    in_term dcf-control ;;

    net-tui)        in_term nmtui ;;
    net-edit)       nm-connection-editor >/dev/null 2>&1 & ;;
    # custom.vpn (modules/vpn.nix). Absent unless that module is enabled, so
    # both arms degrade to a plain "command not found" note rather than a
    # silent no-op.
    # oligarchy-vpn announces the resulting state itself, so no note() here.
    vpn-toggle)     if command -v oligarchy-vpn >/dev/null 2>&1; then oligarchy-vpn toggle >/dev/null 2>&1
                    else note "custom.vpn is not enabled on this host"; fi ;;
    vpn-status)     if command -v oligarchy-vpn >/dev/null 2>&1; then visible oligarchy-vpn status
                    else note "custom.vpn is not enabled on this host"; fi ;;

    sec-status)         visible_system oligarchy-security status ;;
    sec-scan-quick)     visible_system oligarchy-security scan quick ;;
    sec-scan-full)      visible_system oligarchy-security scan full ;;
    sec-egress)         visible_system oligarchy-security egress status ;;
    sec-egress-resolve) visible_system oligarchy-security egress resolve ;;
    sec-events)         visible_system oligarchy-security events ;;
    sec-quarantine)     visible_system oligarchy-security quarantine list ;;

    power-perf)     powerprofilesctl set performance && note "Power → performance" ;;
    power-balanced) powerprofilesctl set balanced && note "Power → balanced" ;;
    power-saver)    powerprofilesctl set power-saver && note "Power → power-saver" ;;
    lock)           systemctl --user start --no-block hyprlock.service ;;
    logout)         wlogout -p layer-shell ;;

    sys-status)     visible bash -c 'oligarchy-ctl status' ;;
    kernel-zen)     set_local kernel zen ;;
    kernel-xanmod)  set_local kernel xanmod ;;
    kernel-latest)  set_local kernel latest ;;
    gpu-amd)        set_local gpu amd ;;
    gpu-intel)      set_local gpu intel ;;
    gpu-optimus)    set_local gpu nvidia-optimus ;;
    rebuild-cmd)    rebuild_cmd_copy ;;
    repo-check)     visible_system repo-update-check ;;
    repo-pull)      visible_system git -C "$FLAKE_DIR" pull --ff-only ;;

    dsp-bench)       visible dsp-bench ;;
    persona-menu)    persona_menu ;;
    persona-show)    note "Persona: $(cat /etc/oligarchy/persona 2>/dev/null || echo minimal)" ;;
    persona-studio)  apply_persona studio  performance 0 64 ;;
    persona-gaming)  apply_persona gaming  performance 1 256 ;;
    persona-dev)     apply_persona dev     balanced    1 256 ;;
    persona-battery) apply_persona battery power-saver 0 512 ;;
    persona-minimal) apply_persona minimal balanced    0 1024 ;;
    persona-apps)    launch_persona_apps ;;
    layout-save)     visible persona-layout save ;;
    layout-restore)  visible persona-layout restore ;;

    warroom)         in_term oligarchy-warroom ;;

    rig-status)      visible bash -c 'dsp-rig status' ;;
    rig-na)          note "Enable custom.dsp in your config to use DSP rigs" ;;
    rig-*)           dsp-rig switch "${1#rig-}" && note "rig → ${1#rig-}" ;;

    *) note "Unknown action: $1"; return 1 ;;
  esac
}

case "${1:-}" in
  status)    status ;;
  cats)      cats ;;
  items)     items "${2:-}" ;;
  all-items) all_items ;;
  run)       shift; run "$@" ;;
  *) echo "usage: oligarchy-ctl {status|cats|items <cat>|all-items|run <action>}" >&2; exit 2 ;;
esac
