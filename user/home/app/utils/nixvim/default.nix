{ inputs, pkgs, ... }:

{
  home.packages = [
    inputs.Neve.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
