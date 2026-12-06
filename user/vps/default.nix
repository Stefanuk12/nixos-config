{ ... }:

{
  imports = [
    ../common/app/shell/sh.nix
    ../common/app/sops.nix
    ../common/app/git.nix
  ];

  nixpkgs.config.allowUnfree = true;
}
