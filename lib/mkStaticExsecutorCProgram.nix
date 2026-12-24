# lib/mkStaticExsecutorCProgram.nix
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Rebuild an Exsecutor C-backend program (one built by
# exsecutor.lib.buildExsecutorCProgram, which keeps the C it generated in
# share/<pname>/<pname>.c) as a statically linked musl binary, using
# pkgsStatic. The generated C and the host are the same sources the glibc
# build compiles, so the output is the same program; only the libc and the
# linkage change. A static binary has no interpreter and no dynamic
# section, so it runs on a system without Nix, such as Slackware or
# Monarchy.
#
#   mkStaticExsecutorCProgram {
#     cProgram = <the C-backend package>;
#     host = "${exsecutor}/examples/somnium/hospes.c";
#   }
{ pkgs
, lib ? pkgs.lib
}:

{ cProgram
, host
  # Passed to the compiler after the fixed -std=c11 -O2 -ffp-contract=off
  # -fno-fast-math that buildExsecutorCProgram uses. Empty means a binary
  # that runs on any x86-64.
, cflags ? [ ]
, pname ? cProgram.pname
}:

pkgs.pkgsStatic.stdenv.mkDerivation {
  inherit pname;
  version = cProgram.version or "0";
  dontUnpack = true;
  buildPhase = ''
    runHook preBuild
    cp ${cProgram}/share/${pname}/${pname}.c ./${pname}.c
    cp ${host} ./host.c
    $CC -static -std=c11 -O2 -ffp-contract=off -fno-fast-math \
      ${lib.escapeShellArgs cflags} \
      ${pname}.c host.c -o ${pname}
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm0755 ${pname} "$out/bin/${pname}"
    runHook postInstall
  '';
  meta = (cProgram.meta or { }) // {
    description = "${pname} (Exsecutor C backend, statically linked against musl)";
  };
}
