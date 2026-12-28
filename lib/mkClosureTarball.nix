# lib/mkClosureTarball.nix
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Export the runtime closure of a derivation as a plain tar archive of
# nix/store/<hash>-<name> trees, the input format of Monarchy's
# scripts/monarchy-nix2txz.sh (see ALH477/Monarchy docs/NIX2TXZ.md):
#
#   tar -cf <name>-closure.tar -C / $(nix-store -qR "$OUT" | sed 's|^/||')
#
# pkgs.closureInfo lists the same paths as nix-store -qR, so the archive can
# be built by Nix itself and copied to a Slackware or Monarchy host that has
# no Nix. Permissions and symlinks are kept as they are in the store.
#
#   mkClosureTarball {
#     package = pkgs.hello;
#     # pname, version: default to package.pname / package.version
#     # compression: "none" (.tar), "gzip" (.tar.gz), "xz" (.tar.xz), "zstd" (.tar.zst)
#     # extraRoots: more derivations whose closures are included
#   }
#
# The result is a directory holding one archive, named
# <pname>-<version>-<arch>-closure.tar[.gz|.xz|.zst].
{ pkgs
, lib ? pkgs.lib
}:

{ package
, pname ? package.pname or (lib.getName package)
, version ? package.version or (lib.getVersion package)
, compression ? "none"
, extraRoots ? [ ]
, meta ? { }
}:

let
  hostPlatform = pkgs.stdenv.hostPlatform;
  linuxArch = hostPlatform.linuxArch or "";
  processor = hostPlatform.uname.processor or "";
  arch =
    if processor == "riscv64" || linuxArch == "riscv" || linuxArch == "riscv64" then "riscv64"
    else if processor == "aarch64" || linuxArch == "arm64" || linuxArch == "aarch64" then "aarch64"
    else if processor == "x86_64" || linuxArch == "x86_64" then "x86_64"
    else if linuxArch == "i386" || processor == "i686" || processor == "i586" then "i586"
    else if processor != "" then processor
    else linuxArch;

  formats = {
    none = { suffix = ""; flag = ""; tool = null; };
    gzip = { suffix = ".gz"; flag = "z"; tool = buildPackages.gzip; };
    xz = { suffix = ".xz"; flag = "J"; tool = buildPackages.xz; };
    zstd = { suffix = ".zst"; flag = "--zstd"; tool = buildPackages.zstd; };
  };
  fmt = formats.${compression} or (throw "mkClosureTarball ${pname}: unknown compression ${compression}");
  archiveName = "${pname}-${version}-${arch}-closure.tar${fmt.suffix}";
  info = pkgs.closureInfo { rootPaths = [ package ] ++ extraRoots; };
  buildPackages =
    if pkgs ? pkgsBuildBuild then pkgs.pkgsBuildBuild
    else if pkgs ? buildPackages then pkgs.buildPackages
    else pkgs;
in
assert lib.assertMsg (builtins.isString pname && pname != "")
  "mkClosureTarball: pname is empty";
pkgs.runCommand "${pname}-${version}-${arch}-closure"
{
  nativeBuildInputs = [
    buildPackages.gnutar
    buildPackages.coreutils
    buildPackages.gnused
  ] ++ lib.optional (fmt.tool != null) fmt.tool;
  passthru = {
    inherit archiveName arch;
    storePaths = info;
  };
  meta = {
    description = "Runtime closure tarball ${archiveName} for monarchy-nix2txz.sh";
    platforms = lib.platforms.linux;
  } // meta;
}
  ''
    mkdir -p "$out"
    mapfile -t paths < <(sed 's|^/||' ${info}/store-paths | sort)
    if [ "''${#paths[@]}" -eq 0 ]; then
      echo "mkClosureTarball: empty closure for ${pname}" >&2
      exit 1
    fi
    tar -C / --sort=name -c${fmt.flag}f "$out/${archiveName}" "''${paths[@]}"
    echo "mkClosureTarball: ${archiveName}: ''${#paths[@]} store path(s), root ${package}"
    tar -t${fmt.flag}f "$out/${archiveName}" | sed -n '1,5p'
  ''
