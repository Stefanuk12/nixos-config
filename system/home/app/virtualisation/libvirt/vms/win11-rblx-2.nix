# Disk: `qemu-img create -f qcow2 -F qcow2 -b /var/lib/libvirt/images/win11-base-new-lg-compressed.qcow2 /var/lib/libvirt/images/win11-rblx-2.qcow2`.
# NVRAM and TPM state are copies of win11-base-new-lg's.

{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-rblx-2";
  uuid = "89bf829d-ecd7-49e0-9f88-530ef393896e";
  varsPath = /var/lib/libvirt/qemu/nvram/win11-rblx-2_VARS.fd;
  diskFile = /var/lib/libvirt/images/win11-rblx-2.qcow2;
  serial = "0037123F594DB2F794C4";
  mac = "52:54:3a:83:9f:b8";
} // {
  vpnNetworks.r2vpn = {
    subnetId = 22;
    region = "uk";
    hostPortRanges = [
      { from = 33882; to = 33882; protocols = [ "tcp" ]; }
      # roblox-executor-mcp bridge.
      { from = 16384; to = 16384; protocols = [ "tcp" ]; }
      # KDE Connect.
      { from = 1714; to = 1764; }
    ];
  };
}
