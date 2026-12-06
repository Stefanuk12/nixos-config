{ pkgs, ... }:

{
  home.packages = with pkgs; [
    android-tools
    ifuse
    libimobiledevice
    openrazer-daemon
    polychromatic
  ];
}
