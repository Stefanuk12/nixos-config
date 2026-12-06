{
  lib,
  config,
  pkgs,
  hostName,
  username,
  ...
}:

{
  imports = [
    ./vars.nix
    ../../system/common/settings.nix
    ../../user/common/settings.nix
    ../../user/${hostName}
  ];

  home.username = username;
  home.homeDirectory = "/home/" + username;

  # hydenix forced 25.05.
  home.stateVersion = "25.05";

  home.packages = with pkgs; [
    kitty
    sops
  ];

  programs.home-manager.enable = true;
}
