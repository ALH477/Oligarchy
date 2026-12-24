# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 DeMoD LLC.
#
# demod-contract — eval-only contract gate for first-class DeMoD integration,
# DSP VM user/image/polkit portability, and DCF control-center script hygiene.
#
#   nix build .#demod-contract
{ pkgs, hosts, mkInstalled }:

let
  lib = pkgs.lib;

  generic = hosts.nixos-generic;
  genericLocal = generic.extendModules {
    modules = [{ custom.demod.enable = true; }];
  };
  genericRemote = generic.extendModules {
    modules = [{
      custom.demod = {
        enable = true;
        engine = "remote";
      };
    }];
  };

  # Installed generic fixture (user: alex, profile: nixos-generic)
  installedBase = mkInstalled ../fixtures/installed/generic-nvidia-desktop;
  installedDemodLocal = installedBase.extendModules {
    modules = [{ custom.demod.enable = true; }];
  };
  installedDemodRemote = installedBase.extendModules {
    modules = [{
      custom.demod = {
        enable = true;
        engine = "remote";
      };
    }];
  };
  installedDsp = installedBase.extendModules {
    modules = [{ custom.vm.dsp.enable = true; }];
  };

  hasPkg = cfg: name:
    builtins.any (p: (p.pname or p.name or "") == name) cfg.environment.systemPackages;

  hasDesktop = cfg: name:
    builtins.any (p: (p.name or "") == "${name}.desktop") cfg.environment.systemPackages;

  diskStr = toString installedDsp.config.custom.vm.dsp.archibaldOS.diskImage;
  alexGroups = installedDsp.config.users.users.alex.extraGroups;
  polkit = installedDsp.config.security.polkit.extraConfig;
  hmBase = installedBase.config.home-manager.users.alex.home.file;
  hmDsp = installedDsp.config.home-manager.users.alex.home.file;

  ctlScripts = [
    ../../home/apps/control-center/oligarchy-ctl.sh
    ../../home/apps/control-center/dcf-control.sh
    ../../home/apps/control-center/oligarchy.sh
  ];

  noPhantomHydramesh = builtins.all
    (p: builtins.match ".*hydramesh-status.*" (builtins.readFile p) == null)
    ctlScripts;

  checks = [
    {
      name = "nixos-generic defaults custom.demod.enable = false";
      ok = generic.config.custom.demod.enable == false;
    }
    {
      name = "nixos-generic defaults custom.demod.engine = local";
      ok = generic.config.custom.demod.engine == "local";
    }
    {
      name = "nixos-generic + demod (local): demod, demod-mixer, demod-dsp-studio installed";
      ok = hasPkg genericLocal.config "demod"
        && hasPkg genericLocal.config "demod-mixer"
        && hasPkg genericLocal.config "demod-dsp-studio";
    }
    {
      name = "nixos-generic + demod (local): .desktop entries and demod-engine user service exist";
      ok = hasDesktop genericLocal.config "demod"
        && hasDesktop genericLocal.config "demod-mixer"
        && hasDesktop genericLocal.config "demod-dsp-studio"
        && (genericLocal.config.systemd.user.services.demod-engine.enable or false);
    }
    {
      name = "nixos-generic + demod (remote): disables local demod-engine and sets remoteAddress";
      ok = !(genericRemote.config.systemd.user.services.demod-engine.enable or false)
        && genericRemote.config.custom.demod.remoteAddress == "10.78.0.2:47000";
    }
    {
      name = "installed generic fixture (alex) + demod (local): launchers, desktop entries, and demod-engine exist";
      ok = hasPkg installedDemodLocal.config "demod"
        && hasPkg installedDemodLocal.config "demod-mixer"
        && hasPkg installedDemodLocal.config "demod-dsp-studio"
        && hasDesktop installedDemodLocal.config "demod"
        && (installedDemodLocal.config.systemd.user.services.demod-engine.enable or false);
    }
    {
      name = "installed generic fixture (alex) + demod (remote): disables local demod-engine";
      ok = !(installedDemodRemote.config.systemd.user.services.demod-engine.enable or false)
        && installedDemodRemote.config.custom.demod.remoteAddress == "10.78.0.2:47000";
    }
    {
      name = "installed generic fixture (alex) + dsp VM: no stray users.users.asher";
      ok = !(installedDsp.config.users.users ? asher);
    }
    {
      name = "installed generic fixture (alex) + dsp VM: alex has libvirtd, kvm, audio";
      ok = builtins.elem "libvirtd" alexGroups
        && builtins.elem "kvm" alexGroups
        && builtins.elem "audio" alexGroups;
    }
    {
      name = "installed generic fixture (alex) + dsp VM: diskImage is a Nix store path";
      ok = builtins.substring 0 11 diskStr == "/nix/store/";
    }
    {
      name = "installed generic fixture (alex) + dsp VM: dsp-arm polkit rule is active";
      ok = builtins.match ".*archibaldos-dsp\\.service.*" polkit != null;
    }
    {
      name = "dsp-status.desktop absent when custom.vm.dsp.enable = false";
      ok = !(hmBase.".local/share/applications/dsp-status.desktop".enable or false);
    }
    {
      name = "dsp-status.desktop present when custom.vm.dsp.enable = true";
      ok = (hmDsp.".local/share/applications/dsp-status.desktop".enable or false);
    }
    {
      name = "control-center scripts do not call nonexistent hydramesh-status";
      ok = noPhantomHydramesh;
    }
  ];

  failed = builtins.filter (c: !c.ok) checks;
  summary = lib.concatMapStringsSep "\n"
    (c: "[${if c.ok then "PASS" else "FAIL"}] ${c.name}")
    checks;
in
assert lib.assertMsg (failed == [ ]) ''
  demod-contract failed (${toString (builtins.length failed)}/${toString (builtins.length checks)}):
  ${summary}
'';
pkgs.runCommand "demod-contract" { } ''
  cat <<'EOF' > $out
  ${summary}
  EOF
  cat $out
''
