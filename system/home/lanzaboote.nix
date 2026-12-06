{
  inputs,
  pkgs,
  lib,
  ...
}:

{
  imports = [
    inputs.lanzaboote.nixosModules.lanzaboote
  ];

  environment.systemPackages = with pkgs; [
    sbctl
  ];

  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
    # Unset keeps all, filling the 1.3G ESP (~165MB per generation).
    configurationLimit = 5;
  };
}
