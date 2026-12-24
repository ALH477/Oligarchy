# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# custom.backplane — Backplane agentic hardware development workspace
# (https://github.com/BackplaneWorks/Backplane).
#
# Opt-in and disabled by default (custom.backplane.enable = false), so hosts
# and the live ISO incur zero extra closure unless explicitly enabled.
{ config, lib, pkgs, inputs ? { }, ... }:

let
  cfg = config.custom.backplane;
  backplaneSrc = inputs.backplane or null;
  defaultPackage = pkgs.callPackage ./package.nix { inherit backplaneSrc; };
in
{
  options.custom.backplane = {
    enable = lib.mkEnableOption ''
      Backplane, the open-source workspace for agentic hardware development
      (KiCad, SolidCraft, FreeCAD, native GPUI desktop app, and local hub).
    '';

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "The Backplane package to install.";
    };

    withGit = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Install git alongside Backplane for design-history checkpoints and
        thread worktrees.
      '';
    };

    withKicad = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Install nixpkgs' KiCad alongside Backplane for ERC, DRC, exports, and
        the 3D viewer. Off by default because Backplane can also manage its
        own Backplane KiCad toolchain during onboarding.
      '';
    };

    hubService = {
      enable = lib.mkEnableOption ''
        a systemd user service that keeps the Backplane hub running in the
        background on login (headless / remote-pairing mode).
      '';

      port = lib.mkOption {
        type = lib.types.port;
        default = 3787;
        description = "TCP port the Backplane hub listens on.";
      };

      extraArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional command-line arguments passed to `backplane --headless`.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      [ cfg.package ]
      ++ lib.optional cfg.withGit pkgs.git
      ++ lib.optional cfg.withKicad pkgs.kicad;

    # Nix manages Backplane upgrades; keep the in-app updater disabled.
    environment.sessionVariables.BACKPLANE_NO_UPDATE = "1";

    systemd.user.services.backplane-hub = lib.mkIf cfg.hubService.enable {
      description = "Backplane agentic hardware development hub";
      wantedBy = [ "default.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = lib.concatStringsSep " " (
          [
            "${cfg.package}/bin/backplane"
            "--headless"
            "--foreground"
            "--port"
            (toString cfg.hubService.port)
          ]
          ++ map lib.escapeShellArg cfg.hubService.extraArgs
        );
        Restart = "on-failure";
        RestartSec = 3;
      };
    };
  };
}
