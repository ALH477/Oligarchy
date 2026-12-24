# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
#
# Backplane (github:BackplaneWorks/Backplane) — open-source workspace for
# agentic hardware development (KiCad, SolidCraft, FreeCAD, native GPUI
# desktop app + local hub).
#
# Repackaged from the official MIT-licensed Linux native release archives
# (backplane-vX.Y.Z-linux-{x64,arm64}-native.tar.gz), SHA256-verified against
# upstream's release SHA256SUMS — the same artifact installed by upstream's
# install.sh and deploy/aur/PKGBUILD.in.
{ lib
, stdenvNoCC
, fetchurl
, autoPatchelfHook
, makeWrapper
, stdenv
, alsa-lib
, at-spi2-atk
, at-spi2-core
, atk
, cairo
, cups
, dbus
, expat
, fontconfig
, freetype
, glib
, libglvnd
, libxkbcommon
, mesa
, nspr
, nss
, pango
, systemd
, vulkan-loader
, wayland
, xorg
, backplaneSrc ? null
}:

let
  version = "0.17.3";

  # Official Linux native release archives from
  # https://github.com/BackplaneWorks/Backplane/releases/tag/v0.17.3
  # Digests verified against v0.17.3/SHA256SUMS.
  sources = {
    x86_64-linux = {
      platform = "linux-x64";
      hash = "sha256-EVmdsy0GtEf2eZB1Bo0FvEk30yLRf7X2lavoxtLhdfk=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-dXynYPXNIStG6sSACAkqzZ579E/KBh9WeH93X0NFDfA=";
    };
  };

  srcInfo = sources.${stdenvNoCC.hostPlatform.system} or
    (throw "backplane: unsupported platform ${stdenvNoCC.hostPlatform.system}");

  # Libraries loaded dynamically via dlopen by GPUI / CEF on Wayland (Hyprland)
  # and X11 hosts.
  runtimeLibs = [
    fontconfig
    freetype
    libglvnd
    libxkbcommon
    mesa
    vulkan-loader
    wayland
    xorg.libX11
    xorg.libxcb
    xorg.libXi
  ];
in
stdenvNoCC.mkDerivation {
  pname = "backplane";
  inherit version;

  src = fetchurl {
    url = "https://github.com/BackplaneWorks/Backplane/releases/download/v${version}/backplane-v${version}-${srcInfo.platform}-native.tar.gz";
    inherit (srcInfo) hash;
  };

  # Archive has no top-level directory.
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    glib
    libxkbcommon
    mesa
    nspr
    nss
    pango
    systemd
    xorg.libX11
    xorg.libXcomposite
    xorg.libXdamage
    xorg.libXext
    xorg.libXfixes
    xorg.libXi
    xorg.libXrandr
    xorg.libxcb
  ];

  # Prebuilt native binaries + libcef.so: preserve as released (matches
  # upstream deploy/aur/PKGBUILD.in options=(!strip !debug)).
  dontStrip = true;
  dontConfigure = true;
  dontBuild = true;

  # autoPatchelfHook patches ELF interpreters and RPATHs while preserving
  # $ORIGIN so backplane-gpui and libcef.so continue resolving bundled libs.
  autoPatchelfIgnoreMissingDeps = [ ];

  installPhase = ''
        runHook preInstall

        mkdir -p "$out/opt/backplane" "$out/bin" \
          "$out/share/applications" \
          "$out/share/icons/hicolor/scalable/apps" \
          "$out/share/icons/hicolor/256x256/apps" \
          "$out/share/licenses/backplane"

        cp -a ./* "$out/opt/backplane/"

        # Wrappers set BACKPLANE_NO_UPDATE=1 because Nix manages upgrades, and
        # expose Wayland/OpenGL/Vulkan dlopen libraries for Hyprland & X11.
        for bin in backplane backplane-hub backplane-step2glb backplane-voice; do
          if [ -x "$out/opt/backplane/$bin" ]; then
            makeWrapper "$out/opt/backplane/$bin" "$out/bin/$bin" \
              --set-default BACKPLANE_NO_UPDATE 1 \
              --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}"
          fi
        done

        makeWrapper "$out/opt/backplane/backplane-gpui" "$out/bin/backplane-app" \
          --set-default BACKPLANE_NO_UPDATE 1 \
          --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}"

        cat > "$out/share/applications/backplane.desktop" <<'DESKTOP'
    [Desktop Entry]
    Type=Application
    Name=Backplane
    Comment=Agentic hardware development
    Exec=backplane-app %u
    Icon=backplane-desktop
    Terminal=false
    Categories=Development;Electronics;
    StartupWMClass=backplane
    MimeType=x-scheme-handler/backplane;
    DESKTOP

        if [ -f "$out/opt/backplane/assets/icon/backplane-desktop.svg" ]; then
          install -Dm644 "$out/opt/backplane/assets/icon/backplane-desktop.svg" \
            "$out/share/icons/hicolor/scalable/apps/backplane-desktop.svg"
        fi
        if [ -f "$out/opt/backplane/assets/icon/backplane-desktop-256.png" ]; then
          install -Dm644 "$out/opt/backplane/assets/icon/backplane-desktop-256.png" \
            "$out/share/icons/hicolor/256x256/apps/backplane-desktop.png"
        fi

        if [ -f "$out/opt/backplane/licenses/LICENSE" ]; then
          install -Dm644 "$out/opt/backplane/licenses/LICENSE" \
            "$out/share/licenses/backplane/LICENSE"
        ${lib.optionalString (backplaneSrc != null) ''
        elif [ -f "${backplaneSrc}/LICENSE" ]; then
          install -Dm644 "${backplaneSrc}/LICENSE" \
            "$out/share/licenses/backplane/LICENSE"
        ''}
        fi

        runHook postInstall
  '';

  meta = with lib; {
    description = "Open-source workspace for agentic hardware development with KiCad, SolidCraft, and FreeCAD";
    homepage = "https://github.com/BackplaneWorks/Backplane";
    changelog = "https://github.com/BackplaneWorks/Backplane/releases/tag/v${version}";
    license = licenses.mit;
    mainProgram = "backplane";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
  };
}
