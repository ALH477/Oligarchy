#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Preflight checks for the Oligarchy Docker image builder. Prints a plain
# report, or JSON with --json (the web wizard's status badges).
#
# Exit status: 0 when nothing is an error (warnings are fine), 1 on an error.
# Thresholds can be overridden for testing: OLIGARCHY_MIN_RAM_GIB (6),
# OLIGARCHY_MIN_DISK_GIB (20).
#
# Only bash and coreutils are used: the nixos/nix image ships no awk.
set -u

json=0
[ "${1:-}" = "--json" ] && json=1

min_ram=${OLIGARCHY_MIN_RAM_GIB:-6}
min_disk=${OLIGARCHY_MIN_DISK_GIB:-20}
repo=${OLIGARCHY_REPO:-/repo}
out=${OLIGARCHY_OUT:-/out}

# Integer tenths of a GiB.
tenths_gib() { echo $(( $1 * 10 / 1048576 )); }
fmt_tenths() { echo "$(( $1 / 10 )).$(( $1 % 10 ))"; }

ids=(); names=(); stats=(); msgs=()
add() { ids+=("$1"); names+=("$2"); stats+=("$3"); msgs+=("$4"); }

# Architecture
arch=$(uname -m)
if [ "$arch" = "x86_64" ]; then
  add arch "Architecture" ok "x86_64"
else
  add arch "Architecture" warn "$arch: Oligarchy images are x86_64. Keep platform: linux/amd64 in docker-compose.yml; on Apple Silicon enable Docker Desktop Settings > General > Use Rosetta for x86_64/amd64 emulation."
fi

# Memory
mem_kib=0
while read -r key value _; do
  if [ "$key" = "MemTotal:" ]; then mem_kib=$value; break; fi
done < /proc/meminfo
[[ $mem_kib =~ ^[0-9]+$ ]] || mem_kib=0
mem_t=$(tenths_gib "$mem_kib")
mem_gib=$(fmt_tenths "$mem_t")
if [ "$mem_t" -ge $(( min_ram * 10 )) ]; then
  add memory "Memory" ok "${mem_gib} GiB available to the container"
else
  add memory "Memory" warn "only ${mem_gib} GiB available to the container; give Docker Desktop at least 8 GiB (Settings > Resources), builds can run out of memory below ${min_ram} GiB"
fi

# Disk
check_disk() { # id name path
  local path=$3
  [ -d "$path" ] || path=$(dirname "$path")
  [ -d "$path" ] || path=/
  local avail_kib avail_t avail_gib
  avail_kib=$(df -Pk "$path" 2>/dev/null | { read -r _; read -r _ _ _ avail _; echo "${avail:-0}"; })
  [[ $avail_kib =~ ^[0-9]+$ ]] || avail_kib=0
  avail_t=$(tenths_gib "$avail_kib")
  avail_gib=$(fmt_tenths "$avail_t")
  if [ "$avail_t" -ge $(( min_disk * 10 )) ]; then
    add "$1" "$2" ok "${avail_gib} GiB free on $path"
  else
    add "$1" "$2" warn "only ${avail_gib} GiB free on $path; free up disk space or raise the Docker Desktop disk limit (Settings > Resources), ${min_disk} GiB or more is recommended"
  fi
}
check_disk disk_nix "Nix store disk (/nix)" /nix
check_disk disk_out "Output disk ($out)" "$out"

# Nix
if command -v nix >/dev/null 2>&1; then
  nixver=$(nix --version 2>/dev/null || echo "nix (version unknown)")
  nixcfg() { nix config show "$1" 2>/dev/null || nix show-config 2>/dev/null | sed -n "s/^$1 = //p"; }
  feats=$(nixcfg experimental-features)
  sandbox=$(nixcfg sandbox)
  if [[ " $feats " == *" nix-command "* && " $feats " == *" flakes "* ]]; then
    if [ "$sandbox" = "false" ]; then
      add nix "Nix" ok "$nixver, flakes enabled, sandbox off"
    else
      add nix "Nix" warn "$nixver, flakes enabled, but sandbox = ${sandbox:-unknown}; set sandbox = false in /etc/nix/nix.conf for Docker Desktop"
    fi
  else
    add nix "Nix" error "$nixver does not have nix-command and flakes enabled (experimental-features = ${feats:-unset})"
  fi
else
  add nix "Nix" error "nix is not installed in this container"
fi

# Source
if [ -f "$repo/flake.nix" ]; then
  add repo "Oligarchy source" ok "local checkout mounted at $repo"
else
  add repo "Oligarchy source" warn "no checkout at $repo; the builder will fetch ${OLIGARCHY_REMOTE:-https://github.com/ALH477/Oligarchy.git} (${OLIGARCHY_REF:-main}) on the first build"
fi

overall=ok
for s in "${stats[@]}"; do
  if [ "$s" = error ]; then overall=error; break; fi
  [ "$s" = warn ] && overall=warn
done

json_escape() {
  local m=$1
  m=${m//\\/\\\\}
  m=${m//\"/\\\"}
  printf '%s' "$m"
}

if [ "$json" = 1 ]; then
  printf '{"status":"%s","checks":[' "$overall"
  for i in "${!ids[@]}"; do
    [ "$i" -gt 0 ] && printf ','
    printf '{"id":"%s","name":"%s","status":"%s","message":"%s"}' "${ids[$i]}" "$(json_escape "${names[$i]}")" "${stats[$i]}" "$(json_escape "${msgs[$i]}")"
  done
  printf ']}\n'
else
  echo "Oligarchy image builder preflight"
  for i in "${!ids[@]}"; do
    case ${stats[$i]} in
      ok) tag="[ ok ]" ;;
      warn) tag="[warn]" ;;
      *) tag="[FAIL]" ;;
    esac
    printf '%s %-24s %s\n' "$tag" "${names[$i]}" "${msgs[$i]}"
  done
  echo "overall: $overall"
fi

[ "$overall" = error ] && exit 1
exit 0
