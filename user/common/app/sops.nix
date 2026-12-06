{ inputs, config, ... }:

{
  imports = [
    inputs.sops-nix.homeManagerModules.sops
  ];
  # Runs at login before any graphical pinentry exists, so the GPG key fails with "Inappropriate
  # ioctl for device"; the passphraseless age key (same as system sops) decrypts these too.
  sops.age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
}
