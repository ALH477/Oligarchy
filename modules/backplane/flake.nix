# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Standalone Backplane Nix flake (https://github.com/BackplaneWorks/Backplane).
# Usable directly (`nix run github:ALH477/Oligarchy?dir=modules/backplane`) or
# imported as a NixOS module (`nixosModules.default`) via `custom.backplane`.
{
  description = "Backplane — open-source workspace for agentic hardware development";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    backplane = {
      url = "github:BackplaneWorks/Backplane/v0.17.3";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, backplane }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs:
        let
          pkg = pkgs.callPackage ./package.nix { backplaneSrc = backplane; };
        in
        {
          default = pkg;
          backplane = pkg;
        });

      apps = forAllSystems (pkgs:
        let
          pkg = self.packages.${pkgs.stdenv.hostPlatform.system}.backplane;
        in
        {
          default = {
            type = "app";
            program = "${pkg}/bin/backplane";
          };
          backplane = {
            type = "app";
            program = "${pkg}/bin/backplane";
          };
          backplane-app = {
            type = "app";
            program = "${pkg}/bin/backplane-app";
          };
        });

      nixosModules.default = { pkgs, ... }@args: {
        imports = [ ./default.nix ];
        custom.backplane.package = nixpkgs.lib.mkDefault
          (pkgs.callPackage ./package.nix { backplaneSrc = backplane; });
      };
    };
}
