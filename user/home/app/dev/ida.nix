{ config, pkgs, ... }:

let
  # Installed imperatively from Hex-Rays' .run installer; the license lives in ~/.idapro.
  idaDir = "${config.home.homeDirectory}/.local/opt/ida-pro-9.5";

  mkIda =
    name: bin:
    pkgs.buildFHSEnv {
      inherit name;
      targetPkgs =
        p: with p; [
          glib
          dbus
          fontconfig
          freetype
          zlib
          libGL
          libxkbcommon
          wayland
          python3
          openssl
          krb5
          libx11
          libxcb
          libxext
          libxrender
          libxi
          libxtst
          pcre2
          gtk3
          pango
          cairo
          gdk-pixbuf
          atk
          harfbuzz
          libsm
          libice
          libxcb-image
          libxcb-keysyms
          libxcb-render-util
          libxcb-wm
          libxcb-cursor
        ];
      runScript = "${idaDir}/${bin}";
    };
in
{
  home.packages = [
    (mkIda "ida" "ida")
    (mkIda "idat" "idat")
  ];

  xdg.desktopEntries.ida = {
    name = "IDA Pro";
    exec = "ida %f";
    icon = "${idaDir}/appico.png";
    type = "Application";
    categories = [ "Development" ];
  };
}
