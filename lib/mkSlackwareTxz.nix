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
# Slackware's format, paths must be relative, every ELF file must be for the
# package architecture, and no file in the package may reference /nix/store
# (ELF interpreter, dynamic section, or any string), so the package cannot
# carry a runtime dependency on the Nix store.
#
# Two modes:
#
#   Static / freestanding (default, relocate = false). Packs entries as
#   given. Unchanged from the first version of this helper.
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
#
#   Relocation (relocate = true). Takes a dynamically linked package and
#   its runtime closure and lays it out under prefix the way Monarchy's
#   scripts/monarchy-nix2txz.sh does: bundled shared libraries, the ELF
#   interpreter and RPATH rewritten with patchelf, shebangs and /nix/store
#   strings rewritten, and /usr/bin wrappers. See lib/relocateSlackwareClosure.sh.
#
#   mkSlackwareTxz {
#     pname = "hello";
#     version = "2.12";
#     relocate = true;
#     package = pkgs.hello;
#     slackDesc = [ ... ];
#   }
{ pkgs
, lib ? pkgs.lib
}:

let
  hostPlatform = pkgs.stdenv.hostPlatform;
  linuxArch = hostPlatform.linuxArch or "";
  processor = hostPlatform.uname.processor or "";
  derivedArch =
    if processor == "riscv64" || linuxArch == "riscv" || linuxArch == "riscv64" then "riscv64"
    else if processor == "aarch64" || linuxArch == "arm64" || linuxArch == "aarch64" then "aarch64"
    else if processor == "x86_64" || linuxArch == "x86_64" then "x86_64"
    else if linuxArch == "i386" || processor == "i686" || processor == "i586" then "i586"
    else if processor != "" then processor
    else linuxArch;
in

{ pname
, version
  # Each: { source, dest, mode ? "0644" }. dest is relative, with no
  # leading "/" and no "." or ".." components. May be empty in relocation
  # mode, where the closure supplies the files.
, entries ? [ ]
  # Exactly 11 lines, each at most 70 characters; "<pname>: " is prepended.
, slackDesc
  # Slackware architecture field of the file name. By default it is derived
  # from the target platform (stdenv.hostPlatform), so a package built with
  # pkgsCross.riscv64 is named riscv64 and one built for aarch64 is named
  # aarch64. nixpkgs' linuxArch says "riscv" and "arm64" for those two, so
  # the mapping goes through uname.processor and normalises linuxArch.
, arch ? derivedArch
  # Build number.
, build ? "1"
  # Build tag, appended to the build number. Slackware itself uses none or
  # a packager's initials; a tag marks who built the package.
, tag ? "oligarchy"
  # Extra files copied into usr/doc/<pname>-<version>/ under their own names.
, docs ? [ ]
  # Optional post-install script, run by installpkg from the root directory.
  # In relocation mode the generated /usr/bin symlink lines are appended.
, doinstSh ? null
  # Refuse files that contain the literal /nix/store even when they are not
  # ELF (scripts, data). Turn off only for a file that names the path in
  # prose.
, forbidStoreStrings ? true
  # Relocation mode: bundle the runtime closure of package under prefix
  # and relocate it, instead of requiring statically linked entries.
, relocate ? false
  # Install prefix inside the target root filesystem (relocation mode).
, prefix ? "/opt/${pname}"
  # The primary derivation whose bin/, libexec/, share/ and etc/ are staged
  # under the prefix (relocation mode).
, package ? null
  # Extra store paths to take shared libraries (and, with keepAllBins,
  # binaries) from. null means the runtime closure of package, computed
  # with pkgs.closureInfo. A list replaces that closure; package itself is
  # always included.
, closure ? null
  # Relocation mode: keep share/doc, share/man, share/info, share/gtk-doc
  # and include/ from the primary store path.
, pruneDev ? true
  # Relocation mode: also stage bin/ from every closure store path, and
  # expose all of them in /usr/bin.
, keepAllBins ? false
, meta ? { }
}:

let
  # readelf -h "Machine:" value expected for each Slackware architecture,
  # the same mapping scripts/monarchy-nix2txz.sh uses.
  elfMachines = {
    riscv64 = "RISC-V";
    x86_64 = "Advanced Micro Devices X86-64";
    aarch64 = "AArch64";
    i586 = "Intel 80386";
  };
  expectedMachine = elfMachines.${arch} or "";

  descCount = builtins.length slackDesc;
  tooLong = lib.filter (l: lib.stringLength l > 70) slackDesc;
  badChars = lib.filter (l: lib.hasInfix "\n" l) slackDesc;

  badDest = d:
    lib.hasPrefix "/" d
    || lib.any (c: c == "" || c == "." || c == "..") (lib.splitString "/" d);
  badDests = lib.filter badDest (map (e: e.dest) entries);

  badPrefix =
    !(lib.hasPrefix "/" prefix)
    || prefix == "/"
    || lib.hasSuffix "/" prefix
    || lib.any (c: c == "" || c == "." || c == "..") (lib.tail (lib.splitString "/" prefix));

  entryScript = e: ''
    mkdir -p "$root/${lib.escapeShellArg (dirOf e.dest)}"
    cp -L ${lib.escapeShellArg "${e.source}"} "$root/${e.dest}"
    chmod ${e.mode or "0644"} "$root/${e.dest}"
  '';
  docScript = d: ''
    cp -L ${lib.escapeShellArg "${d}"} "$root/usr/doc/${pname}-${version}/${baseNameOf (toString d)}"
    chmod 0644 "$root/usr/doc/${pname}-${version}/${baseNameOf (toString d)}"
  '';

  closureInfo =
    if !relocate || package == null then null
    else if closure == null then pkgs.closureInfo { rootPaths = [ package ]; }
    else pkgs.closureInfo { rootPaths = [ package ] ++ closure; };

  # Tools run on the build machine. For a native pkgs that is pkgs itself.
  # For pkgsCross.riscv64, buildPackages.binutils is the cross wrapper, whose
  # tools carry the riscv64-unknown-linux-gnu- prefix, so readelf is not on
  # PATH; pkgsBuildBuild is the build platform's own package set and has the
  # unprefixed, runnable readelf, file, tar and xz.
  buildPackages =
    if pkgs ? pkgsBuildBuild then pkgs.pkgsBuildBuild
    else if pkgs ? buildPackages then pkgs.buildPackages
    else pkgs;
in
assert lib.assertMsg (descCount == 11)
  "mkSlackwareTxz ${pname}: slackDesc must have exactly 11 lines, got ${toString descCount}";
assert lib.assertMsg (tooLong == [ ])
  "mkSlackwareTxz ${pname}: slackDesc lines longer than 70 characters: ${lib.concatStringsSep " | " tooLong}";
assert lib.assertMsg (badChars == [ ])
  "mkSlackwareTxz ${pname}: slackDesc lines must not contain newlines";
assert lib.assertMsg (relocate || entries != [ ])
  "mkSlackwareTxz ${pname}: entries is empty";
assert lib.assertMsg (badDests == [ ])
  "mkSlackwareTxz ${pname}: destinations must be relative, without . or ..: ${lib.concatStringsSep " " badDests}";
assert lib.assertMsg (!relocate || package != null)
  "mkSlackwareTxz ${pname}: relocate = true needs package";
assert lib.assertMsg (!relocate || !badPrefix)
  "mkSlackwareTxz ${pname}: prefix must be an absolute path without a trailing slash, . or ..: ${prefix}";
assert lib.assertMsg (arch != "")
  "mkSlackwareTxz ${pname}: could not derive the Slackware architecture; pass arch";
pkgs.runCommand "${pname}-${version}-${arch}-${build}${tag}.txz"
{
  nativeBuildInputs = [
    buildPackages.gnutar
    buildPackages.xz
    buildPackages.binutils
    buildPackages.file
    buildPackages.gnugrep
    buildPackages.findutils
    buildPackages.coreutils
  ] ++ lib.optionals relocate [
    buildPackages.patchelf
    buildPackages.python3
  ];
  passthru = {
    txzName = "${pname}-${version}-${arch}-${build}${tag}.txz";
    inherit arch;
  } // lib.optionalAttrs relocate { inherit prefix; };
  meta = {
    description = "Slackware package ${pname}-${version}-${arch}-${build}${tag}.txz";
    platforms = lib.platforms.linux;
  } // meta;
}
  ''
    root=$TMPDIR/pkgroot
    mkdir -p "$root/install"
    arch=${lib.escapeShellArg arch}
    prefix=${lib.escapeShellArg prefix}
    pname=${lib.escapeShellArg pname}

    ${lib.concatMapStringsSep "\n" entryScript entries}

    ${lib.optionalString (docs != [ ]) ''
      mkdir -p "$root/usr/doc/${pname}-${version}"
      ${lib.concatMapStringsSep "\n" docScript docs}
    ''}

    ${lib.optionalString (doinstSh != null) ''
      cp ${lib.escapeShellArg "${doinstSh}"} "$root/install/doinst.sh"
      chmod 0755 "$root/install/doinst.sh"
    ''}

    ${lib.optionalString relocate ''
      reloc_primary=${lib.escapeShellArg "${package}"}
      reloc_closure=${lib.escapeShellArg "${closureInfo}/store-paths"}
      reloc_prune=${if pruneDev then "1" else "0"}
      reloc_keep_all_bins=${if keepAllBins then "1" else "0"}
      PATCHELF=${lib.escapeShellArg "${lib.getExe buildPackages.patchelf}"}
      export reloc_primary reloc_closure reloc_prune reloc_keep_all_bins PATCHELF
      # shellcheck source=/dev/null
      source ${./relocateSlackwareClosure.sh}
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

    # Check 2: every ELF file is for the package architecture. readelf -h
    # reports the machine; a closure that mixes architectures (for example a
    # build-host tool that leaked into a riscv64 closure) is refused.
    expected=${lib.escapeShellArg expectedMachine}
    fail=0
    elfs=0
    seen=""
    while IFS= read -r -d ''' f; do
      file -b "$f" | grep -q '^ELF' || continue
      rel=''${f#"$root/"}
      mach=$(readelf -h "$f" 2>/dev/null | awk -F: '/^[[:space:]]*Machine:/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit }')
      case "$mach" in
        "RISC-V") elfarch=riscv64 ;;
        "Advanced Micro Devices X86-64") elfarch=x86_64 ;;
        "AArch64") elfarch=aarch64 ;;
        "Intel 80386") elfarch=i586 ;;
        *) elfarch="unknown" ;;
      esac
      case " $seen " in
        *" $elfarch "*) ;;
        *) seen="$seen $elfarch" ;;
      esac
      if [ "$elfarch" = unknown ]; then
        echo "mkSlackwareTxz: $rel: unsupported ELF machine '$mach'" >&2
        fail=1
      elif [ "$arch" = noarch ]; then
        echo "mkSlackwareTxz: $rel: ELF ($elfarch) in a noarch package" >&2
        fail=1
      elif [ -n "$expected" ] && [ "$mach" != "$expected" ]; then
        echo "mkSlackwareTxz: $rel: ELF machine '$mach' ($elfarch) does not match package arch $arch (expected '$expected')" >&2
        fail=1
      elif [ -z "$expected" ] && [ "$elfarch" != "$arch" ]; then
        echo "mkSlackwareTxz: $rel: ELF machine '$mach' ($elfarch) does not match package arch $arch" >&2
        fail=1
      fi
    done < <(find "$root" -type f -print0)
    set -- $seen
    if [ "$#" -gt 1 ]; then
      echo "mkSlackwareTxz: mixed ELF architectures in package:$*" >&2
      fail=1
    fi
    if [ "$fail" -ne 0 ]; then
      echo "mkSlackwareTxz: refusing to package ${pname}: ELF architecture mismatch" >&2
      exit 1
    fi
    echo "mkSlackwareTxz: ELF architecture ok ($arch)"

    # Check 3: no /nix/store runtime dependency, and relative paths only.
    fail=0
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
    while IFS= read -r -d ''' lnk; do
      rel=''${lnk#"$root/"}
      case "$(readlink "$lnk")" in
        *nix/store/*)
          echo "mkSlackwareTxz: $rel: symlink points into /nix/store: $(readlink "$lnk")" >&2
          fail=1
          ;;
      esac
    done < <(find "$root" -type l -print0)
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
