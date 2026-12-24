# modules/screensaver/vexillum.nix
# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Builds the native Exsecutor "vexillum" screensaver engine from
# ./vexillum/vexillum.exsc using either exsc's C backend (fast,
# frame-buffered via exsecutor's examples/somnium/hospes.c) or the
# freestanding fasmg reference build (zero libc).
{ pkgs
, exsecutor
, backend ? "c"
, cflags ? [ ]
}:

let
  cSrc = pkgs.runCommand "vexillum-c-src" { } ''
    mkdir -p "$out"
    cp ${./vexillum}/vexillum.exsc "$out/vexillum.exsc"
    cp ${exsecutor}/examples/somnium/hospes.c "$out/hospes.c"
  '';
in
if backend == "c" then
  exsecutor.lib.buildExsecutorCProgram
  {
    pname = "vexillum";
    version = "0.1.0";
    src = cSrc;
    sources = [ "vexillum.exsc" ];
    host = "hospes.c";
    inherit cflags;
    meta = {
      description = "vexillum -- animated heraldic Exsecutor screensaver (C backend)";
      license = pkgs.lib.licenses.bsd3;
      platforms = [ "x86_64-linux" ];
      mainProgram = "vexillum";
    };
  }
else
  exsecutor.lib.buildExsecutorProgram {
    pname = "vexillum";
    version = "0.1.0";
    src = ./vexillum;
    sources = [ "vexillum.exsc" ];
    meta = {
      description = "vexillum -- animated heraldic Exsecutor screensaver (freestanding reference build)";
      license = pkgs.lib.licenses.bsd3;
      platforms = [ "x86_64-linux" ];
      mainProgram = "vexillum";
    };
  }
