# lib/relocateSlackwareClosure.sh
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Relocation mode of lib/mkSlackwareTxz.nix. Sourced by the builder after the
# package root ($root) and install/ exist. It turns a Nix runtime closure into
# a self-contained tree under $prefix, following the same steps as Monarchy's
# scripts/monarchy-nix2txz.sh (ALH477/Monarchy, abb89e0):
#
#   1. copy the primary store path's bin/, libexec/, share/, etc/ into <prefix>
#   2. auto-stage secondary-store binaries that primary wrapper scripts call
#   3. bundle *.so* from lib, lib64 and *-linux-*/lib{,64} of every closure path
#   4. patchelf: interpreter <prefix>/lib/<loader>, RPATH $ORIGIN/../lib
#      (executables) or $ORIGIN (libraries)
#   5. rewrite shebangs and text /nix/store/<hash>-<name> to <prefix>
#   6. scrub ELF /nix/store/<hash>-<name> in place, padded with "/" to the
#      exact original byte length
#   7. /usr/bin wrappers exporting plugin/data directories, or doinst symlinks
#
# The ELF architecture guard and the /nix/store gate run afterwards in
# mkSlackwareTxz.nix, over the whole package root.
#
# shellcheck disable=SC2154 # root, prefix, pname, arch, PATCHELF and reloc_* come from the caller
# Inputs (environment): root, prefix, reloc_primary, reloc_closure (file with
# one store path per line), reloc_prune (0/1), reloc_keep_all_bins (0/1),
# pname, PATCHELF.

prefix_rel=${prefix#/}
stage="$root/$prefix_rel"
mkdir -p "$root/usr/bin" "$stage/bin" "$stage/lib"

copy_tree_writable() {
  [ -d "$1" ] || return 0
  mkdir -p "$2"
  cp -a "$1/." "$2/"
  chmod -R u+w "$2" 2>/dev/null || true
}

# --- 1. primary store path ---------------------------------------------------
primary="$reloc_primary"
if [ ! -d "$primary" ]; then
  echo "mkSlackwareTxz: relocation: primary store path is not a directory: $primary" >&2
  exit 1
fi
echo "mkSlackwareTxz: relocation: primary $(basename "$primary"), prefix $prefix"
copy_tree_writable "$primary/bin" "$stage/bin"
copy_tree_writable "$primary/libexec" "$stage/libexec"
copy_tree_writable "$primary/share" "$stage/share"
copy_tree_writable "$primary/etc" "$stage/etc"

primary_bins=""
if [ -d "$stage/bin" ]; then
  primary_bins=$(find "$stage/bin" -maxdepth 1 \( -type f -o -type l \) -printf '%f\n' | sort)
fi

closure_paths=$(cat "$reloc_closure")

# --- 2. secondary-store binaries referenced by wrapper scripts ---------------
if [ "$reloc_keep_all_bins" = 1 ]; then
  for d in $closure_paths; do
    [ "$d" = "$primary" ] && continue
    copy_tree_writable "$d/bin" "$stage/bin"
  done
else
  # Repeat until nothing new is staged, so a secondary wrapper that calls a
  # third store binary is followed too. Staged binaries stay internal under
  # <prefix>/bin and are not exposed in /usr/bin.
  changed=1
  while [ "$changed" = 1 ]; do
    changed=0
    while IFS= read -r -d '' sb; do
      if file -b "$sb" | grep -q '^ELF'; then continue; fi
      while IFS= read -r ref; do
        [ -n "$ref" ] || continue
        ref_store=${ref#/nix/store/}
        ref_entry=${ref_store%%/bin/*}
        ref_prog=${ref_store#*/bin/}
        case "$ref_prog" in
          "" | */*) continue ;;
        esac
        src="/nix/store/$ref_entry/bin/$ref_prog"
        if [ -e "$src" ] && [ ! -e "$stage/bin/$ref_prog" ] && [ ! -L "$stage/bin/$ref_prog" ]; then
          cp -a "$src" "$stage/bin/$ref_prog"
          chmod -R u+w "$stage/bin/$ref_prog" 2>/dev/null || true
          echo "mkSlackwareTxz: relocation: staged secondary binary $ref_prog from $ref_entry"
          changed=1
        fi
      done < <(grep -aoE '/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+/bin/[A-Za-z0-9._+-]+' "$sb" 2>/dev/null | sort -u || true)
    done < <(find "$stage/bin" -maxdepth 1 -type f -print0)
  done
fi

if [ "$reloc_prune" = 1 ]; then
  rm -rf \
    "$stage/share/doc" \
    "$stage/share/man" \
    "$stage/share/info" \
    "$stage/share/gtk-doc" \
    "$stage/include"
fi

# --- 3. bundle shared libraries ----------------------------------------------
bundled_interp=""
bundled=0
for d in $closure_paths; do
  for libdir in "$d/lib" "$d/lib64" "$d"/*-linux-*/lib "$d"/*-linux-*/lib64; do
    [ -d "$libdir" ] || continue
    while IFS= read -r -d '' f; do
      bn=$(basename "$f")
      case "$bn" in
        *.a | *.la | *.o | *.pc) continue ;;
      esac
      case "$bn" in
        *.so | *.so.*) ;;
        *) continue ;;
      esac
      if [ -f "$f" ] && [ ! -L "$f" ]; then
        if ! file -b "$f" | grep -q '^ELF'; then
          continue
        fi
      fi
      if [ ! -e "$stage/lib/$bn" ] && [ ! -L "$stage/lib/$bn" ]; then
        cp -a "$f" "$stage/lib/$bn"
        if [ -f "$stage/lib/$bn" ] && [ ! -L "$stage/lib/$bn" ]; then
          chmod u+w "$stage/lib/$bn" 2>/dev/null || true
        fi
        bundled=$((bundled + 1))
      fi
      case "$bn" in
        ld-linux*.so.* | ld-musl-*.so.*)
          if [ -z "$bundled_interp" ]; then
            bundled_interp="$bn"
          fi
          ;;
      esac
    done < <(find "$libdir" -maxdepth 1 \( -type f -o -type l \) -print0)

    for plugdir in spa-0.2 pipewire-0.3 jack lua gconv; do
      if [ -d "$libdir/$plugdir" ]; then
        copy_tree_writable "$libdir/$plugdir" "$stage/lib/$plugdir"
      fi
    done
  done
done

# Library symlinks that pointed into /nix/store: retarget to the bundled copy.
while IFS= read -r -d '' lnk; do
  tgt=$(readlink "$lnk")
  case "$tgt" in
    /nix/store/*)
      tbase=$(basename "$tgt")
      if [ -e "$stage/lib/$tbase" ] || [ -L "$stage/lib/$tbase" ]; then
        ln -sf "$tbase" "$lnk"
      else
        rm -f "$lnk"
      fi
      ;;
  esac
done < <(find "$stage/lib" -type l -print0)

rmdir "$stage/libexec" 2>/dev/null || true
rmdir "$stage/share" 2>/dev/null || true
rmdir "$stage/etc" 2>/dev/null || true
echo "mkSlackwareTxz: relocation: bundled $bundled shared library file(s)"

# --- 4. patchelf -------------------------------------------------------------
case "$arch" in
  riscv64) default_loader="ld-linux-riscv64-lp64d.so.1" ;;
  x86_64) default_loader="ld-linux-x86-64.so.2" ;;
  aarch64) default_loader="ld-linux-aarch64.so.1" ;;
  i586) default_loader="ld-linux.so.2" ;;
  *) default_loader="" ;;
esac
if [ -n "$bundled_interp" ]; then
  target_interp="$prefix/lib/$bundled_interp"
elif [ -n "$default_loader" ]; then
  target_interp="$prefix/lib/$default_loader"
else
  target_interp=""
fi

relocated=0
while IFS= read -r -d '' f; do
  file -b "$f" | grep -q '^ELF' || continue
  bn=$(basename "$f")
  rel=${f#"$stage/"}
  is_ldso=0
  case "$bn" in
    ld-linux*.so.* | ld-musl-*.so.*) is_ldso=1 ;;
  esac
  [ "$is_ldso" = 1 ] && continue
  chmod u+w "$f" 2>/dev/null || true
  if readelf -l "$f" 2>/dev/null | grep -q 'Requesting program interpreter:'; then
    if [ -z "$target_interp" ]; then
      echo "mkSlackwareTxz: relocation: $rel needs an interpreter, but no loader is known for arch $arch" >&2
      exit 1
    fi
    "$PATCHELF" --set-interpreter "$target_interp" "$f"
  fi
  if readelf -l "$f" 2>/dev/null | grep -q '^[[:space:]]*DYNAMIC[[:space:]]'; then
    case "$rel" in
      bin/* | libexec/*) rpath='$ORIGIN/../lib' ;;
      lib/*/*/*) rpath='$ORIGIN/../..' ;;
      lib/*/*) rpath='$ORIGIN/..' ;;
      lib/*) rpath='$ORIGIN' ;;
      *) rpath="$prefix/lib" ;;
    esac
    "$PATCHELF" --set-rpath "$rpath" "$f"
  fi
  relocated=$((relocated + 1))
done < <(find "$stage" -type f -print0)
echo "mkSlackwareTxz: relocation: patchelf processed $relocated ELF file(s); interpreter ${target_interp:-none}"

# --- 5/6. rewrite text, scrub ELF -------------------------------------------
rewrite_text_file() {
  PREFIX_ENV="$prefix" python3 - "$1" <<'PYEOF'
import os, re, sys
path = sys.argv[1]
prefix = os.environ["PREFIX_ENV"]
with open(path, "rb") as fh:
    data = fh.read()
text = data.decode("utf-8", errors="surrogateescape")
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/sh\b", "#!/bin/sh", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/bash\b", "#!/usr/bin/env bash", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/env\b", "#!/usr/bin/env", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/([^\s]+)", r"#!/usr/bin/env \1", text)
text = re.sub(r"/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+", lambda m: prefix, text)
with open(path, "wb") as fh:
    fh.write(text.encode("utf-8", errors="surrogateescape"))
PYEOF
}

# Exact-length replacement: /nix/store/<32-char hash>-<name> (L bytes) becomes
# <prefix> followed by "/" repeated L - len(prefix) times. Keeping the byte
# length preserves C NUL-terminated strings, length-prefixed slices and every
# later file offset. A prefix that is not shorter than the store path is left
# alone, and the /nix/store gate then fails the build.
scrub_elf_store_strings() {
  python3 - "$1" "$prefix" <<'PYEOF'
import re, sys
path, prefix = sys.argv[1], sys.argv[2].encode("ascii")
with open(path, "rb") as fh:
    data = fh.read()
def repl(m):
    orig = m.group(0)
    diff = len(orig) - len(prefix)
    return prefix + (b"/" * diff) if diff >= 0 else orig
out = re.sub(rb"/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+", repl, data)
if out != data:
    assert len(out) == len(data)
    with open(path, "wb") as fh:
        fh.write(out)
PYEOF
}

while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q '^ELF'; then
    if grep -aq '/nix/store' "$f"; then
      chmod u+w "$f" 2>/dev/null || true
      before=$(stat -c %s "$f")
      scrub_elf_store_strings "$f"
      after=$(stat -c %s "$f")
      if [ "$before" != "$after" ]; then
        echo "mkSlackwareTxz: relocation: scrub changed the size of ${f#"$root/"}" >&2
        exit 1
      fi
    fi
  elif grep -aq '/nix/store' "$f"; then
    chmod u+w "$f" 2>/dev/null || true
    rewrite_text_file "$f"
  fi
done < <(find "$stage" -type f -print0)

# Symlinks anywhere under the prefix that still point into the store: retarget
# them, relatively, to the same path under the prefix when it exists. Anything
# left is caught by the /nix/store gate.
python3 - "$stage" <<'PYEOF'
import os, sys
stage = sys.argv[1]
for dirpath, dirs, files in os.walk(stage):
    for name in dirs + files:
        p = os.path.join(dirpath, name)
        if not os.path.islink(p):
            continue
        tgt = os.readlink(p)
        if not tgt.startswith("/nix/store/"):
            continue
        parts = tgt.split("/")
        if len(parts) <= 4:
            continue
        dest = os.path.join(stage, *parts[4:])
        if os.path.lexists(dest):
            os.remove(p)
            os.symlink(os.path.relpath(dest, dirpath), p)
PYEOF

# --- 7. /usr/bin wrappers or doinst.sh symlinks ------------------------------
need_env=0
env_lines=()
if [ -d "$stage/lib/spa-0.2" ]; then
  need_env=1
  env_lines+=("export SPA_PLUGIN_DIR=\"\${SPA_PLUGIN_DIR:-$prefix/lib/spa-0.2}\"")
fi
if [ -d "$stage/lib/pipewire-0.3" ]; then
  need_env=1
  env_lines+=("export PIPEWIRE_MODULE_DIR=\"\${PIPEWIRE_MODULE_DIR:-$prefix/lib/pipewire-0.3}\"")
fi
if [ -d "$stage/lib/jack" ]; then
  need_env=1
  env_lines+=("export JACK_DRIVER_DIR=\"\${JACK_DRIVER_DIR:-$prefix/lib/jack}\"")
fi
if [ -d "$stage/lib/gconv" ]; then
  need_env=1
  env_lines+=("export GCONV_PATH=\"\${GCONV_PATH:-$prefix/lib/gconv}\"")
fi
if [ -d "$stage/share/lua" ]; then
  lua_paths=""
  for luaver in "$stage"/share/lua/*; do
    [ -d "$luaver" ] || continue
    v=$(basename "$luaver")
    lua_paths="$lua_paths$prefix/share/lua/$v/?.lua;$prefix/share/lua/$v/?/init.lua;"
  done
  if [ -n "$lua_paths" ]; then
    need_env=1
    env_lines+=("export LUA_PATH=\"$lua_paths\${LUA_PATH:-;}\"")
  fi
fi
if [ -d "$stage/lib/lua" ]; then
  lua_cpaths=""
  for luaver in "$stage"/lib/lua/*; do
    [ -d "$luaver" ] || continue
    v=$(basename "$luaver")
    lua_cpaths="$lua_cpaths$prefix/lib/lua/$v/?.so;"
  done
  if [ -n "$lua_cpaths" ]; then
    need_env=1
    env_lines+=("export LUA_CPATH=\"$lua_cpaths\${LUA_CPATH:-;}\"")
  fi
fi

is_exposed_bin() {
  [ "$reloc_keep_all_bins" = 1 ] && return 0
  printf '%s\n' "$primary_bins" | grep -qxF -- "$1"
}

has_doinst=0
if [ -d "$stage/bin" ]; then
  while IFS= read -r -d '' b; do
    bn=$(basename "$b")
    is_exposed_bin "$bn" || continue
    if [ -e "$root/usr/bin/$bn" ] || [ -L "$root/usr/bin/$bn" ]; then
      echo "mkSlackwareTxz: relocation: usr/bin/$bn is already provided by entries" >&2
      exit 1
    fi
    if [ "$need_env" = 1 ]; then
      {
        echo "#!/bin/sh"
        echo "# Wrapper generated by Oligarchy mkSlackwareTxz for $pname"
        for line in "${env_lines[@]}"; do
          printf '%s\n' "$line"
        done
        echo "exec \"$prefix/bin/$bn\" \"\$@\""
      } > "$root/usr/bin/$bn"
      chmod 0755 "$root/usr/bin/$bn"
    else
      printf '( cd usr/bin ; rm -rf %s ; ln -sf ../../%s/bin/%s %s )\n' "$bn" "$prefix_rel" "$bn" "$bn" >> "$root/install/doinst.sh"
      has_doinst=1
    fi
  done < <(find "$stage/bin" -maxdepth 1 \( -type f -o -type l \) -print0 | sort -z)
fi
if [ -f "$root/install/doinst.sh" ]; then
  chmod 0755 "$root/install/doinst.sh"
fi
if [ -z "$(find "$root/usr/bin" -mindepth 1 -maxdepth 1 2>/dev/null)" ]; then
  rmdir "$root/usr/bin" 2>/dev/null || true
fi
echo "mkSlackwareTxz: relocation: /usr/bin uses $([ "$need_env" = 1 ] && echo "environment wrappers" || echo "doinst.sh symlinks")$([ "$has_doinst" = 1 ] && echo "" || true)"
