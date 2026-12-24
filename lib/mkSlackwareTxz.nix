# lib/mkSlackwareTxz.nix
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Build a Slackware package (<pname>-<version>-<arch>-<build><tag>.txz) from
# files a Nix derivation already produced, for installing on Slackware or
# Monarchy with installpkg. See docs/slackware-export.md.
#
# The result is a directory holding the .txz. Inside the derivation the
# package is checked before it is written: install/slack-desc must be in
# Slackware's format, paths must be relative, and no file in the package
# may reference /nix/store (ELF interpreter, dynamic section, or any
# string), so the package cannot carry a runtime dependency on the Nix
# store.
#
#   mkSlackwareTxz {
#     pname = "vexillum";
#     version = "0.1.0";
#     entries = [
#       { source = "${pkg}/bin/vexillum"; dest = "usr/bin/vexillum"; mode = "0755"; }
#     ];
#     slackDesc = [ "vexillum (an Exsecutor screensaver)" "" ... ];  # exactly 11
#     docs = [ ./README ];  # optional, installed in usr/doc/<pname>-<version>/
#     doinstSh = null;      # optional install/doinst.sh
#   }
{ pkgs
, lib ? pkgs.lib
}:

{ pname
, version
  # Each: { source, dest, mode ? "0644" }. dest is relative, with no
  # leading "/" and no "." or ".." components.
, entries
  # Exactly 11 lines, each at most 70 characters; "<pname>: " is prepended.
, slackDesc
  # Slackware architecture field of the file name.
, arch ? "x86_64"
  # Build number.
, build ? "1"
  # Build tag, appended to the build number. Slackware itself uses none or
  # a packager's initials; a tag marks who built the package.
, tag ? "oligarchy"
  # Extra files copied into usr/doc/<pname>-<version>/ under their own names.
, docs ? [ ]
  # Optional post-install script, run by installpkg from the root directory.
, doinstSh ? null
  # Refuse files that contain the literal /nix/store even when they are not
  # ELF (scripts, data). Turn off only for a file that names the path in
  # prose.
, forbidStoreStrings ? true
, meta ? { }
}:

let
  descCount = builtins.length slackDesc;
  tooLong = lib.filter (l: lib.stringLength l > 70) slackDesc;
  badChars = lib.filter (l: lib.hasInfix "\n" l) slackDesc;

  badDest = d:
    lib.hasPrefix "/" d
    || lib.any (c: c == "" || c == "." || c == "..") (lib.splitString "/" d);
  badDests = lib.filter badDest (map (e: e.dest) entries);

  entryScript = e: ''
    mkdir -p "$root/${lib.escapeShellArg (dirOf e.dest)}"
    cp -L ${lib.escapeShellArg "${e.source}"} "$root/${e.dest}"
    chmod ${e.mode or "0644"} "$root/${e.dest}"
  '';
  docScript = d: ''
    cp -L ${lib.escapeShellArg "${d}"} "$root/usr/doc/${pname}-${version}/${baseNameOf (toString d)}"
    chmod 0644 "$root/usr/doc/${pname}-${version}/${baseNameOf (toString d)}"
  '';
in
assert lib.assertMsg (descCount == 11)
  "mkSlackwareTxz ${pname}: slackDesc must have exactly 11 lines, got ${toString descCount}";
assert lib.assertMsg (tooLong == [ ])
  "mkSlackwareTxz ${pname}: slackDesc lines longer than 70 characters: ${lib.concatStringsSep " | " tooLong}";
assert lib.assertMsg (badChars == [ ])
  "mkSlackwareTxz ${pname}: slackDesc lines must not contain newlines";
assert lib.assertMsg (entries != [ ])
  "mkSlackwareTxz ${pname}: entries is empty";
assert lib.assertMsg (badDests == [ ])
  "mkSlackwareTxz ${pname}: destinations must be relative, without . or ..: ${lib.concatStringsSep " " badDests}";
pkgs.runCommand "${pname}-${version}-${arch}-${build}${tag}.txz"
{
  nativeBuildInputs = [
    pkgs.gnutar
    pkgs.xz
    pkgs.binutils
    pkgs.file
    pkgs.gnugrep
    pkgs.findutils
    pkgs.coreutils
  ];
  passthru = {
    txzName = "${pname}-${version}-${arch}-${build}${tag}.txz";
  };
  meta = {
    description = "Slackware package ${pname}-${version}-${arch}-${build}${tag}.txz";
    platforms = [ "x86_64-linux" ];
  } // meta;
}
  ''
    root=$TMPDIR/pkgroot
    mkdir -p "$root/install"

    ${lib.concatMapStringsSep "\n" entryScript entries}

    ${lib.optionalString (docs != [ ]) ''
      mkdir -p "$root/usr/doc/${pname}-${version}"
      ${lib.concatMapStringsSep "\n" docScript docs}
    ''}

    ${lib.optionalString (doinstSh != null) ''
      cp ${lib.escapeShellArg "${doinstSh}"} "$root/install/doinst.sh"
      chmod 0755 "$root/install/doinst.sh"
    ''}

    # install/slack-desc: Slackware's header and handy ruler, then exactly
    # 11 lines "<pname>: <text>".
    {
      cat ${./slack-desc-header}
      ${lib.concatMapStringsSep "\n" (l: "printf '%s\\n' ${lib.escapeShellArg "${pname}: ${l}"}") slackDesc}
    } > "$root/install/slack-desc"

    # Check 1: slack-desc format.
    desc="$root/install/slack-desc"
    n=$(grep -c '^${pname}: ' "$desc" || true)
    if [ "$n" -ne 11 ]; then
      echo "mkSlackwareTxz: install/slack-desc has $n '${pname}: ' lines, expected 11" >&2
      exit 1
    fi
    if ! grep -q '^# *|-----handy-ruler-' "$desc"; then
      echo "mkSlackwareTxz: install/slack-desc lacks the handy-ruler line" >&2
      exit 1
    fi
    while IFS= read -r line; do
      body=''${line#"${pname}: "}
      if [ "''${#body}" -gt 70 ]; then
        echo "mkSlackwareTxz: slack-desc line longer than 70 characters: $line" >&2
        exit 1
      fi
    done < <(grep '^${pname}: ' "$desc")
    echo "mkSlackwareTxz: install/slack-desc ok (11 lines, each <= 70 characters)"

    # Check 2: no /nix/store runtime dependency, and relative paths only.
    fail=0
    elfs=0
    while IFS= read -r -d ''' f; do
      rel=''${f#"$root/"}
      case "$rel" in
        /* | ../* | */../*)
          echo "mkSlackwareTxz: absolute or parent path in package: $rel" >&2
          fail=1
          ;;
      esac
      if file -b "$f" | grep -q '^ELF'; then
        elfs=$((elfs + 1))
        if readelf -l "$f" 2>/dev/null | grep -q 'program interpreter: /nix/store'; then
          echo "mkSlackwareTxz: $rel: ELF interpreter is in /nix/store" >&2
          fail=1
        fi
        if readelf -d "$f" 2>/dev/null | grep -E 'NEEDED|RPATH|RUNPATH' | grep -q '/nix/store'; then
          echo "mkSlackwareTxz: $rel: dynamic section names /nix/store" >&2
          fail=1
        fi
        if grep -aq '/nix/store' "$f"; then
          echo "mkSlackwareTxz: $rel: ELF file contains the string /nix/store" >&2
          fail=1
        fi
        echo "mkSlackwareTxz: ELF $rel: $(file -b "$f" | cut -d, -f1-3)"
      elif [ "${if forbidStoreStrings then "1" else "0"}" = 1 ] && grep -aq '/nix/store' "$f"; then
        echo "mkSlackwareTxz: $rel: contains the string /nix/store" >&2
        fail=1
      fi
      if head -c 2 "$f" | grep -q '#!' && head -n 1 "$f" | grep -q '/nix/store'; then
        echo "mkSlackwareTxz: $rel: script interpreter is in /nix/store" >&2
        fail=1
      fi
    done < <(find "$root" -type f -print0)
    if [ "$fail" -ne 0 ]; then
      echo "mkSlackwareTxz: refusing to package ${pname}: /nix/store reference or bad path" >&2
      exit 1
    fi
    echo "mkSlackwareTxz: no /nix/store references ($elfs ELF file(s) inspected)"

    # Package: root-owned, relative paths, tar.xz.
    mkdir -p "$out"
    tar -C "$root" --owner=0 --group=0 --numeric-owner --sort=name \
      -cJf "$out/${pname}-${version}-${arch}-${build}${tag}.txz" .
    tar -tvJf "$out/${pname}-${version}-${arch}-${build}${tag}.txz"
  ''
