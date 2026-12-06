{ pkgs, ... }:

{
  imports = [
    ./libvirt
    ./qemu
    ./kernel.nix
    ./autovirt
  ];

  programs = {
    dconf.enable = true;
    virt-manager.enable = true;
  };

  environment.systemPackages = with pkgs; [
    spice
    spice-protocol
    virt-viewer
    virtio-win
    win-spice
    distrobox
  ];

  virtualisation.spiceUSBRedirection.enable = true;
  services.spice-vdagentd.enable = true;
}
