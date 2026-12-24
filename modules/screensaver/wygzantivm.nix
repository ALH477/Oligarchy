# modules/screensaver/wygzantivm.nix
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Builds the native Exsecutor "wygzantivm" screensaver engine from
# ./wygzantivm/wygzantivm.exsc using either exsc's C backend (fast,
# frame-buffered via exsecutor's examples/somnium/hospes.c) or the
# freestanding fasmg reference build (zero libc).
{ pkgs
, exsecutor
, backend ? "c"
, cflags ? [ ]
}:

let
  cSrc = pkgs.runCommand "wygzantivm-c-src" { } ''
    mkdir -p "$out"
    cp ${./wygzantivm}/wygzantivm.exsc "$out/wygzantivm.exsc"
    cp ${exsecutor}/examples/somnium/hospes.c "$out/hospes.c"
  '';
in
if backend == "c" then
  exsecutor.lib.buildExsecutorCProgram
  {
    pname = "wygzantivm";
    version = "0.1.0";
    src = cSrc;
    sources = [ "wygzantivm.exsc" ];
    host = "hospes.c";
    inherit cflags;
    meta = {
      description = "wygzantivm -- animated heraldic Exsecutor screensaver (C backend)";
      license = pkgs.lib.licenses.bsd3;
      platforms = [ "x86_64-linux" ];
      mainProgram = "wygzantivm";
    };
  }
else
  exsecutor.lib.buildExsecutorProgram {
    pname = "wygzantivm";
    version = "0.1.0";
    src = ./wygzantivm;
    sources = [ "wygzantivm.exsc" ];
    meta = {
      description = "wygzantivm -- animated heraldic Exsecutor screensaver (freestanding reference build)";
      license = pkgs.lib.licenses.bsd3;
      platforms = [ "x86_64-linux" ];
      mainProgram = "wygzantivm";
    };
  }
