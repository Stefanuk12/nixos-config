{ inputs, pkgs, ... }:

let
  gpuEnv = import ../../../../hosts/home/gpu-env.nix;
in
{
  imports = [
    inputs.steam-launch-options.homeManagerModules.default
  ];

  programs.mangohud.enable = true;
  home.packages = [ (gpuEnv.onDgpu pkgs pkgs.lutris) ];

  programs.steam-launch-options = {
    enable = true;

    appLaunchOptions = {};

    userDataIds = [
      "280400742"
      "1126791433"
    ];
  };
}