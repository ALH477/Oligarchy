{ config, pkgs, lib, primaryUsername ? "asher", ... }:

{
  home = {
    homeDirectory = "/home/${primaryUsername}";
    username = primaryUsername;
    stateVersion = "25.11";

    sessionVariables = {
      EDITOR = "nvim";
      BROWSER = "brave";
      TERMINAL = "kitty";
    };
  };

  programs.home-manager.enable = true;
}
