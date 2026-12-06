{ pkgs, ... }:

{
  # The iMessage bridge itself runs in the osx-imessage VM.
  home.packages = [
    pkgs.beeper
    pkgs.beeper-bridge-manager
  ];
}
