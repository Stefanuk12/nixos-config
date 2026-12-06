{ inputs, ... }:

{
  imports = [
    inputs.nixos-hardware.nixosModules.common-gpu-amd
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-pc-ssd
  ];

  programs.hyprland = {
    enable = true;
    withUWSM = true;
  };

  # Headroom for xdph's fd leak; the real fix is the overlay patch in flake.nix.
  systemd.user.services.xdg-desktop-portal-hyprland = {
    overrideStrategy = "asDropin";
    serviceConfig.LimitNOFILE = 65536;
  };

  services.gvfs.enable = true;
  services.libinput.enable = true;
  programs.zsh.enable = true;

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  boot.supportedFilesystems = [ "ntfs" ];
}
