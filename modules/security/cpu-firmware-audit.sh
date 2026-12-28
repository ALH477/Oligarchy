#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause

# Read-only report. Run with sudo to include the kernel log when dmesg is restricted.
set -u
export LC_ALL=C

root="${OLIGARCHY_CPU_AUDIT_ROOT:-}"

if [ "$#" -gt 0 ]; then
  case "$1" in
    -h|--help)
      echo "Usage: oligarchy-cpu-firmware-audit"
      echo "Print a read-only report of CPU microcode, vulnerabilities, driver and firmware state."
      echo "Use sudo to include kernel log messages when access to dmesg is restricted."
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
fi

show_file() {
  local label="$1" path="$root$2" value
  if [ -r "$path" ] && value=$(cat -- "$path" 2>/dev/null) && [ -n "$value" ]; then
    printf '%s: %s\n' "$label" "$value"
  else
    printf '%s: unavailable\n' "$label"
  fi
}

echo "== CPU and microcode =="
if [ -r "$root/proc/cpuinfo" ]; then
  awk '
    function flush(   key) {
      if (seen) {
        key = "vendor=" (vendor == "" ? "unavailable" : vendor) " model=" (model == "" ? "unavailable" : model) " microcode=" (microcode == "" ? "unavailable" : microcode)
        if (!(key in counts)) order[++total] = key
        counts[key]++
      }
      seen = 0; vendor = ""; model = ""; microcode = ""
    }
    /^[[:space:]]*$/ { flush(); next }
    {
      seen = 1
      colon = index($0, ":")
      if (colon == 0) next
      name = substr($0, 1, colon - 1)
      value = substr($0, colon + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", name)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
      if (name == "vendor_id") vendor = value
      else if (name == "model name") model = value
      else if (name == "microcode") microcode = value
    }
    END {
      flush()
      if (total == 0) print "CPU information unavailable"
      for (i = 1; i <= total; i++)
        printf "%s logical CPU(s): %s\n", counts[order[i]], order[i]
    }
  ' "$root/proc/cpuinfo"
else
  echo "CPU information unavailable"
fi

echo
echo "== CPU vulnerabilities =="
found=0
for path in "$root"/sys/devices/system/cpu/vulnerabilities/*; do
  [ -e "$path" ] || continue
  found=1
  name=${path##*/}
  show_file "$name" "/sys/devices/system/cpu/vulnerabilities/$name"
done
[ "$found" -eq 1 ] || echo "unavailable"

echo
echo "== Management co-processor drivers =="
release=$(uname -r)
if [ -r "$root/proc/sys/kernel/osrelease" ]; then
  release=$(cat "$root/proc/sys/kernel/osrelease")
fi

if [ -r "$root/proc/modules" ]; then
  awk '$1 == "mei" || $1 ~ /^mei[_-]/ || $1 == "ccp" || $1 == "ccp_crypto" || $1 == "psp" {
    print "loaded: " $1; found = 1
  } END { if (!found) print "loaded: none reported" }' "$root/proc/modules"
else
  echo "loaded modules: unavailable"
fi

builtin_list=""
for candidate in "$root/run/booted-system/kernel-modules/lib/modules/$release/modules.builtin" "$root/lib/modules/$release/modules.builtin" "$root/usr/lib/modules/$release/modules.builtin"; do
  if [ -r "$candidate" ]; then
    builtin_list="$candidate"
    break
  fi
done
if [ -n "$builtin_list" ]; then
  awk '{
    n = split($0, parts, "/")
    name = parts[n]
    sub(/\.ko.*$/, "", name)
    gsub(/-/, "_", name)
    if (name == "mei" || name ~ /^mei_/ || name == "ccp" || name == "ccp_crypto" || name == "psp") {
      print "built-in: " name; found = 1
    }
  } END { if (!found) print "built-in: none reported" }' "$builtin_list"
else
  echo "built-in modules: unavailable"
fi

found=0
for path in "$root"/dev/mei* "$root"/dev/sev "$root"/dev/sev-guest "$root"/dev/psp* "$root"/dev/tpm* "$root"/dev/tpmrm*; do
  if [ -e "$path" ] || [ -L "$path" ]; then
    printf 'device: %s\n' "${path#"$root"}"
    found=1
  fi
done
[ "$found" -eq 1 ] || echo "devices: none reported"

echo
echo "== Configured driver blacklists =="
found=0
for path in "$root"/etc/modprobe.d/*.conf "$root"/run/modprobe.d/*.conf; do
  [ -r "$path" ] || continue
  if grep -Eq '^[[:space:]]*(blacklist|install)[[:space:]]+(mei([_-][[:alnum:]_-]*)?|ccp(_crypto)?|psp)([[:space:]]|$)' "$path"; then
    found=1
    grep -E '^[[:space:]]*(blacklist|install)[[:space:]]+(mei([_-][[:alnum:]_-]*)?|ccp(_crypto)?|psp)([[:space:]]|$)' "$path" |
      while IFS= read -r line; do printf '%s: %s\n' "${path#"$root"}" "$line"; done
  fi
done
[ "$found" -eq 1 ] || echo "none reported"

echo
echo "== Boot command line =="
show_file "kernel command line" /proc/cmdline

echo
echo "== IOMMU =="
found=0
for path in "$root"/sys/class/iommu/*; do
  [ -e "$path" ] || continue
  printf 'iommu: %s\n' "${path##*/}"
  found=1
done
[ "$found" -eq 1 ] || echo "none reported"

echo
echo "== BIOS / UEFI =="
show_file "BIOS vendor" /sys/class/dmi/id/bios_vendor
show_file "BIOS version" /sys/class/dmi/id/bios_version
show_file "BIOS date" /sys/class/dmi/id/bios_date
show_file "system vendor" /sys/class/dmi/id/sys_vendor
show_file "system product" /sys/class/dmi/id/product_name
show_file "board vendor" /sys/class/dmi/id/board_vendor
show_file "board name" /sys/class/dmi/id/board_name

echo
echo "== Kernel log (firmware, microcode, co-processors, IOMMU) =="
status=0
if [ -n "$root" ]; then
  logs=$(cat "$root/dmesg" 2>/dev/null) || status=$?
else
  logs=$(dmesg 2>/dev/null) || status=$?
fi
if [ "$status" -ne 0 ]; then
  echo "kernel log unavailable (try: sudo oligarchy-cpu-firmware-audit)"
else
  matches=$(printf '%s\n' "$logs" | grep -Ei 'microcode|ucode|\bmei([_-][[:alnum:]_-]*)?\b|management engine|intel.*\b(me|csme)\b|\bccp\b|\bpsp\b|\bsev\b|dmi:|bios|iommu|dmar|amd-vi|\btpm\b' || true)
  if [ -n "$matches" ]; then
    printf '%s\n' "$matches"
  else
    echo "no matching kernel log messages"
  fi
fi

echo
echo "This report reflects only what Linux exposes. It cannot detect or rule out hardware backdoors,"
echo "and the absence of a host driver does not mean Intel ME or AMD PSP is disabled."
