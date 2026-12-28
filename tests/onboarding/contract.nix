# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# onboarding-contract — oligarchy-new-host / oligarchy-doctor unit tests, and
# evaluation of a host the helper generated, with ordinary local.nix overrides.
#   nix build .#onboarding-contract
{ pkgs, mkInstalled }:

let
  lib = pkgs.lib;
  c = (mkInstalled ../fixtures/installed/onboarding-generated).config;
  base = (mkInstalled ../fixtures/installed/generic-no-platform).config;
  names = cfg: map (p: p.name or "") cfg.environment.systemPackages;
  has = cfg: n: lib.any (x: x == n || lib.hasPrefix (n + "-") x) (names cfg);
  failedAssertions = cfg: map (a: a.message) (lib.filter (a: !a.assertion) cfg.assertions);

  checks = [
    {
      name = "local.nix overrides installer answers without mkForce";
      ok = c.networking.hostName == "renamed"
        && c.custom.user.fullName == "Maria Changed"
        && c.time.timeZone == "Asia/Tokyo"
        && c.i18n.defaultLocale == "en_GB.UTF-8"
        && c.custom.locale.keyboard.layout == "gb"
        && c.custom.locale.keyboard.variant == "";
    }
    {
      name = "generated account and Git identity are the user's";
      ok = c.custom.user.name == "maria" && c.users.users ? maria
        && !(c.users.users ? asher)
        && c.home-manager.users.maria.programs.git.settings.user == {
        name = "Maria Changed";
        email = "maria@example.com";
      };
    }
    {
      name = "owner can declare SSH keys; installed default remains empty";
      ok = c.users.users.maria.openssh.authorizedKeys.keys == [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOnboardingTestKey maria@example.com" ]
        && base.custom.user.sshAuthorizedKeys == [ ];
    }
    {
      name = "local GPU and optional features apply";
      ok = c.custom.platform.gpu == "intel" && c.custom.demod.enable && c.custom.screensaver.enable;
    }
    {
      name = "installed system ships onboarding tools and guide";
      ok = has c "oligarchy-onboarding" && c.environment.etc ? "oligarchy/onboarding.md";
    }
    {
      name = "generated and default installed systems have no failed assertions";
      ok = failedAssertions c == [ ] && failedAssertions base == [ ];
    }
  ];
  failed = lib.filter (x: !x.ok) checks;
  report = lib.concatMapStringsSep "\n" (x: (if x.ok then "PASS: " else "FAIL: ") + x.name) checks;
  tools = import ../../installer/onboarding.nix { inherit pkgs; };
in
pkgs.runCommand "onboarding-contract"
{
  inherit report;
  passAsFile = [ "report" ];
  nativeBuildInputs = [ pkgs.python3 pkgs.git ];
} ''
  cat "$reportPath"; echo
  ${if failed == [ ] then "" else "exit 1"}
  mkdir -p src/installer src/tests/onboarding src/tests/fixtures/installed/generic-no-platform
  cp ${../../installer/onboarding.py} src/installer/onboarding.py
  cp ${../../installer/hw-detect.py} src/installer/hw-detect.py
  cp ${./test_onboarding.py} src/tests/onboarding/test_onboarding.py
  cp ${../fixtures/installed/generic-no-platform/hardware-configuration.nix} \
    src/tests/fixtures/installed/generic-no-platform/hardware-configuration.nix
  python3 src/tests/onboarding/test_onboarding.py
  ${tools}/bin/oligarchy-new-host --help > /dev/null
  ${tools}/bin/oligarchy-doctor --help > /dev/null
  ${tools}/bin/oligarchy-hw-detect --help > /dev/null
  touch $out
''
