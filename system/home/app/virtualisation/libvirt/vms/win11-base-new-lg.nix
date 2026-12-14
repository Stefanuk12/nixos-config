{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-base-new-lg";
  uuid = "efce5830-f0d6-454b-8df9-4cbf022b3c47";
  varsPath = /var/lib/libvirt/qemu/nvram/win11-base-new-lg_VARS.fd;
  diskFile = /var/lib/libvirt/images/win11-base-new-lg-compressed.qcow2;
  serial = "173E65783CCFD2151143";
  mac = "52:54:3a:c8:28:b8";
} // {
  frozen = true;
  vpnNetworks.lgvpn = {
    subnetId = 20;
    region = "uk";
  };
}
