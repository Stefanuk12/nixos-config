{ pkgs, ... }:

let
  # Dolphin (Qt 6.11) crashes with a Wayland protocol error under Hyprland 0.55; drop once fixed.
  # XWayland runs at 1x (force_zero_scaling), so the G95NC's 1.25 scale is set by hand.
  dolphin-xcb = pkgs.symlinkJoin {
    name = "dolphin-xcb";
    paths = [ pkgs.kdePackages.dolphin ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/dolphin --set QT_QPA_PLATFORM xcb --set QT_SCALE_FACTOR 1.25
    '';
  };
in
{
  # p7zip/unrar: libarchive alone can't open password-protected archives in Ark.
  home.packages = with pkgs; [
    dolphin-xcb
    kdePackages.ark
    kdePackages.kio-extras
    p7zip
    unrar
  ];
}
