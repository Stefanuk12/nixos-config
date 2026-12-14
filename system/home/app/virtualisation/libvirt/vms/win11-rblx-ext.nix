# Disk: `qemu-img create -f qcow2 -F qcow2 -b /var/lib/libvirt/images/win11-base-new-lg-compressed.qcow2 /var/lib/libvirt/images/win11-rblx-ext.qcow2`.
# NVRAM and TPM state are copies of win11-base-new-lg's.

{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-rblx-ext";
  uuid = "81e8e77c-3e4c-45ec-ab90-2aae74ad70c1";
  varsPath = /var/lib/libvirt/qemu/nvram/win11-rblx-ext_VARS.fd;
  diskFile = /var/lib/libvirt/images/win11-rblx-ext.qcow2;
  serial = "4CE640CAF16DE8B9DA21";
  mac = "52:54:3a:33:09:6a";
} // {
  vpnNetworks.extvpn = {
    subnetId = 16;
    region = "uk";
    hostPortRanges = [
      { from = 33882; to = 33882; protocols = [ "tcp" ]; }
      # roblox-executor-mcp bridge.
      { from = 16384; to = 16384; protocols = [ "tcp" ]; }
      # KDE Connect.
      { from = 1714; to = 1764; }
    ];
    bridge = "ext-br";
    interfacePrefix = "ext";
    servicePrefix = "rblx-ext";
    gatewayMac = "02:00:00:16:00:02";
    transitIPv6Prefix = "fd93:9701:1d01";
  };
}
