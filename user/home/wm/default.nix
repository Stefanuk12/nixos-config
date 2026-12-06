{ config, ... }:

{
  imports = [
    ./osd_placement.nix
    ./session_restore.nix
    ./hyprland.nix
    ./noctalia.nix
    ./theme.nix
  ];
}
