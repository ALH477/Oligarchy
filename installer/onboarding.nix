# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# oligarchy-new-host and oligarchy-doctor, plus oligarchy-hw-detect for
# installed machines (the ISO carries its own copy of the detector).
{ pkgs }:

pkgs.runCommand "oligarchy-onboarding"
{
  nativeBuildInputs = [ pkgs.makeWrapper ];
  meta = {
    description = "Create and check a personal Oligarchy host configuration";
    license = pkgs.lib.licenses.bsd3;
    platforms = pkgs.lib.platforms.linux;
    mainProgram = "oligarchy-new-host";
  };
} ''
  mkdir -p $out/bin $out/libexec/oligarchy-onboarding
  cp ${./onboarding.py} $out/libexec/oligarchy-onboarding/onboarding.py
  cp ${./hw-detect.py} $out/libexec/oligarchy-onboarding/hw-detect.py

  makeWrapper ${pkgs.python3}/bin/python3 $out/bin/oligarchy-new-host \
    --add-flags $out/libexec/oligarchy-onboarding/onboarding.py \
    --add-flags new-host \
    --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.pciutils pkgs.git ]} \
    --set OLIGARCHY_ZONEINFO ${pkgs.tzdata}/share/zoneinfo
  makeWrapper ${pkgs.python3}/bin/python3 $out/bin/oligarchy-doctor \
    --add-flags $out/libexec/oligarchy-onboarding/onboarding.py \
    --add-flags doctor \
    --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.git ]}
  makeWrapper ${pkgs.python3}/bin/python3 $out/bin/oligarchy-hw-detect \
    --add-flags $out/libexec/oligarchy-onboarding/hw-detect.py \
    --prefix PATH : ${pkgs.pciutils}/bin
''
