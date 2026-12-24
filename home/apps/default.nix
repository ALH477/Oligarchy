{ config, pkgs, lib, theme ? { }, features ? { }, username ? "asher", osConfig ? { }, ... }:

let
  p = theme; # Shorthand for palette

  # Git identity comes from custom.user (modules/user.nix), not a literal: a
  # machine installed from the ISO is somebody else's, and a hardcoded
  # identity here would sign every commit they make with the maintainer's
  # name and address. The fallbacks are for standalone Home Manager, where
  # osConfig is { }.
  gitName = osConfig.custom.user.fullName or "Asher";
  gitEmail = osConfig.custom.user.email or "demodllc@gmail.com";
in
{
  # ════════════════════════════════════════════════════════════════════════════
  # Qt/GTK Theming + Hyprland App Modules
  # ════════════════════════════════════════════════════════════════════════════
  # KDE/Plasma session modules (kde-globals/kwin/plasma/input/baloo/colorscheme,
  # dolphin, konsole) were removed with the Plasma desktop — Hyprland is the sole
  # session. Kvantum/Qt/GTK theming stays for remaining Qt apps (kdenlive, qt6ct).
  imports = [
    ./theme-variants.nix # Per-theme palette.json + manifest (theme-switch.sh's data source)
    ./wallpaper-variants.nix # Per-theme generated gradient wallpaper (theme-switch.sh swaps it live)
    ./kvantum.nix # Kvantum Qt theme engine (theme-aware)
    ./qt-theming.nix # Qt5/6 configuration
    ./gtk-theming.nix # GTK 3/4 theming (theme-aware)
    ./wofi.nix # Wofi launcher config
    ./wlogout.nix # Wlogout power menu
    ./hyprlock.nix # Hyprlock screen lock
    ./control-center.nix # Unified control hub (oligarchy-menu / -control / -ctl)
    ./desktop-entries.nix # App launcher entries for Wofi
  ];

  # Floorp is the distro-default browser: Hyprland's $browser launches it
  # (home/hyprland/default.nix) and xdg opens links in it. Brave stays
  # installed for sites that insist on Chromium.
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = [ "floorp.desktop" ];
      "x-scheme-handler/http" = [ "floorp.desktop" ];
      "x-scheme-handler/https" = [ "floorp.desktop" ];
      "application/xhtml+xml" = [ "floorp.desktop" ];
    };
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Mako Notifications
  # ════════════════════════════════════════════════════════════════════════════
  services.mako = {
    enable = true;
    settings = {
      background-color = p.surface + "f2"; # Surface with 95% opacity
      text-color = p.text;
      border-color = p.accent;
      border-radius = 14;
      border-size = 2;
      padding = "14";
      margin = "12";
      default-timeout = 5000;
      font = "JetBrains Mono 11";
      icons = true;
      max-icon-size = 48;
      layer = "overlay";
      anchor = "top-right";
      width = 380;
      max-visible = 4;
      sort = "-time";
      progress-color = "over ${p.accent}";

      # Urgency levels
      "urgency=low" = {
        border-color = p.textDim;
        default-timeout = 3000;
      };
      "urgency=normal" = {
        border-color = p.accent;
        default-timeout = 5000;
      };
      "urgency=critical" = {
        border-color = p.error;
        default-timeout = 0;
        ignore-timeout = true;
      };
    };
  };

  # ════════════════════════════════════════════════════════════════════════════
  # Git
  # ════════════════════════════════════════════════════════════════════════════
  programs.git = {
    enable = true;
    settings = {
      # was "${username}@localhost" — every commit authored on this box would
      # carry an unroutable identity GitHub can't associate with your account.
      # A null email is left unset: git then refuses to commit until one is
      # configured, which beats guessing.
      user = { name = gitName; } // lib.optionalAttrs (gitEmail != null) { email = gitEmail; };
      init.defaultBranch = "main";
      pull.rebase = true;
      push.autoSetupRemote = true;
      core.editor = "nvim";
      # Route GitHub HTTPS auth through gh's stored credential (backed by
      # gnome-keyring, unlocked at login via PAM). Without this a git push over
      # HTTPS has no helper and falls back to whatever askpass GUI is installed
      # — the ancient x11-ssh-askpass box is exactly that fallback. Declarative
      # here so a fresh profile keeps working instead of silently losing the
      # helper the way a ~/.gitconfig-only `gh auth setup-git` does.
      # Only when programs.gh is OFF (below). When it is on, home-manager's gh
      # module already sets this helper itself -- as the list
      # [ "" "gh auth git-credential" ] (gitCredentialHelper, default on) --
      # and a string definition beside that list is a type error. That went
      # unseen on nixos-asher, the one evaluated host with enableDev, while
      # its two assertion failures aborted eval first.
      credential."https://github.com".helper =
        lib.mkIf (!(features.enableDev or false))
          "${config.programs.gh.package}/bin/gh auth git-credential";
    };
  };

  # LazyGit - TUI Git client
  programs.lazygit = lib.mkIf (features.enableDev or false) {
    enable = true;
  };

  # GitHub CLI. HTTPS protocol: a freshly installed machine has no GitHub SSH
  # key, and pointing gh at SSH then falling through to git push is what used to
  # surface the ancient askpass dialog. HTTPS + the credential helper above is
  # the silent path (token lives in the keyring). SSH still works for anyone
  # with a key configured — this only sets the default gh picks.
  programs.gh = lib.mkIf (features.enableDev or false) {
    enable = true;
    settings = {
      git_protocol = "https";
    };
  };

  # Additional app configurations (rofi, dunst, etc.) would go here
  # Import from separate files if they get large:
  # imports = [ ./rofi.nix ./dunst.nix ];
}
