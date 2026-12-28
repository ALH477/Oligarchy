# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Imported by mkInstalled only: the tools and the guide a new user needs after
# the first boot. Built with the host's pkgs so x86_64 and aarch64 both work.
{ config, pkgs, lib, ... }:

{
  options.custom.onboarding.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Install Oligarchy's host setup tools, hardware detector and getting-started guide.";
  };

  config = lib.mkIf config.custom.onboarding.enable {
    environment.systemPackages = [ (import ./onboarding.nix { inherit pkgs; }) ];
    environment.etc."oligarchy/onboarding.md".source = ../docs/onboarding.md;
  };
}
