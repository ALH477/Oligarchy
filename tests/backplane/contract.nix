# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# backplane-contract — eval-only contract gate for custom.backplane
# (default-off posture, opt-in packages/env/hub service, and package metadata).
#
#   nix build .#backplane-contract
{ pkgs, hosts, backplanePkg }:

let
  lib = pkgs.lib;

  generic = hosts.nixos-generic;
  genericEnabled = generic.extendModules {
    modules = [{ custom.backplane.enable = true; }];
  };
  genericFull = generic.extendModules {
    modules = [{
      custom.backplane = {
        enable = true;
        withKicad = true;
        hubService = {
          enable = true;
          port = 3790;
        };
      };
    }];
  };

  hasPkg = cfg: name:
    builtins.any (p: (p.pname or p.name or "") == name) cfg.environment.systemPackages;

  checks = [
    {
      name = "nixos-generic defaults custom.backplane.enable = false";
      ok = generic.config.custom.backplane.enable == false;
    }
    {
      name = "nixos-generic does not install backplane or hub service when disabled";
      ok = !(hasPkg generic.config "backplane")
        && !(generic.config.systemd.user.services.backplane-hub.enable or false);
    }
    {
      name = "custom.backplane.enable = true installs backplane, git, and BACKPLANE_NO_UPDATE=1";
      ok = hasPkg genericEnabled.config "backplane"
        && hasPkg genericEnabled.config "git"
        && !(hasPkg genericEnabled.config "kicad")
        && (genericEnabled.config.environment.sessionVariables.BACKPLANE_NO_UPDATE or "") == "1"
        && !(genericEnabled.config.systemd.user.services.backplane-hub.enable or false);
    }
    {
      name = "custom.backplane withKicad + hubService installs kicad and configures backplane-hub user service";
      ok = hasPkg genericFull.config "backplane"
        && hasPkg genericFull.config "kicad"
        && (genericFull.config.systemd.user.services.backplane-hub.enable or false)
        && lib.hasInfix "--headless --foreground --port 3790"
        (genericFull.config.systemd.user.services.backplane-hub.serviceConfig.ExecStart or "");
    }
    {
      name = "packages.backplane exposes version 0.17.3 and mainProgram = backplane";
      ok = (backplanePkg.pname or "") == "backplane"
        && (backplanePkg.version or "") == "0.17.3"
        && (backplanePkg.meta.mainProgram or "") == "backplane";
    }
  ];

  failed = builtins.filter (c: !c.ok) checks;
  summary = lib.concatMapStringsSep "\n"
    (c: "${if c.ok then "PASS" else "FAIL"}: ${c.name}")
    checks;
in
if failed != [ ] then
  throw ("backplane-contract failed:\n" + summary)
else
  pkgs.runCommand "backplane-contract" { } ''
    cat <<'EOF' > "$out"
    ${summary}
    EOF
    cat "$out"
  ''
