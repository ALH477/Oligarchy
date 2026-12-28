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

  genericGuitar = generic.extendModules {
    modules = [{
      custom.demod = {
        enable = true;
        guitarMode.enable = true;
      };
    }];
  };
  genericGuitarCustom = generic.extendModules {
    modules = [{
      custom.demod = {
        enable = true;
        guitarMode = {
          enable = true;
          quantum = 128;
          host = "carla";
        };
      };
    }];
  };
  genericGuitarNoDemod = generic.extendModules {
    modules = [{ custom.demod.guitarMode.enable = true; }];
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
      name = "nixos-generic defaults custom.demod.guitarMode.enable = false";
      ok = generic.config.custom.demod.guitarMode.enable == false
        && genericLocal.config.custom.demod.guitarMode.enable == false;
    }
    {
      name = "guitar mode off: no oligarchy-guitar-mode helper, no 91-demod-guitar-mode drop-in, no LV2_PATH (plain and demod-enabled hosts)";
      ok = builtins.all
        (c:
          !(hasPkg c "oligarchy-guitar-mode")
          && !((c.services.pipewire.extraConfig.pipewire or { }) ? "91-demod-guitar-mode")
          && !((c.environment.sessionVariables or { }) ? LV2_PATH))
        [ generic.config genericLocal.config genericRemote.config installedDemodLocal.config ];
    }
    {
      name = "guitar mode on: evaluates with no failed assertions";
      ok = builtins.all (a: a.assertion) genericGuitar.config.assertions;
    }
    {
      name = "guitar mode on: PipeWire drop-in 91-demod-guitar-mode sets 48000 Hz / 64 samples, min 32, max 2048";
      ok =
        let
          pw = genericGuitar.config.services.pipewire.extraConfig.pipewire;
          d = (pw."91-demod-guitar-mode"."context.properties" or { });
        in
        d."default.clock.rate" == 48000
        && d."default.clock.quantum" == 64
        && d."default.clock.min-quantum" == 32
        && d."default.clock.max-quantum" == 2048
        # persona clock block is left intact underneath
        && pw ? "20-low-latency";
    }
    {
      name = "guitar mode on: quantum is configurable (128)";
      ok = genericGuitarCustom.config.services.pipewire.extraConfig.pipewire."91-demod-guitar-mode"."context.properties"."default.clock.quantum" == 128;
    }
    {
      name = "guitar mode on: JACK bridge and RTKit enabled";
      ok = genericGuitar.config.services.pipewire.jack.enable
        && genericGuitar.config.security.rtkit.enable;
    }
    {
      name = "guitar mode on: helper, desktop entry and curated guitar/bass stack installed";
      ok = hasPkg genericGuitar.config "oligarchy-guitar-mode"
        && hasDesktop genericGuitar.config "oligarchy-guitar-mode"
        && builtins.all (n: hasPkg genericGuitar.config n) [
        "guitarix"
        "carla"
        "lsp-plugins"
        "calf"
        "dragonfly-reverb"
        "GxPlugins.lv2"
        "neural-amp-modeler-lv2"
        "lingot"
        "qjackctl"
        "qpwgraph"
        "jack-example-tools"
      ]
        && (genericGuitar.config.environment.sessionVariables ? LV2_PATH);
    }
    {
      name = "guitar mode on: existing DeMoD launchers still installed";
      ok = hasPkg genericGuitar.config "demod"
        && hasPkg genericGuitar.config "demod-mixer"
        && hasPkg genericGuitar.config "demod-dsp-studio";
    }
    {
      name = "guitar mode without custom.demod.enable fails an assertion";
      ok = builtins.any
        (a: !a.assertion && builtins.match ".*requires custom\\.demod\\.enable = true.*" a.message != null)
        genericGuitarNoDemod.config.assertions;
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
