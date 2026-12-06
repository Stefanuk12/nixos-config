{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "gaming";
  uuid = "6b78bf45-54fa-4b41-a59d-0dc28238e512";
  diskFile = /var/lib/libvirt/images/gaming.qcow2;
  varsPath = /var/lib/libvirt/qemu/nvram/gaming_VARS.fd;
  serial = "CA02B951469E16C91DDA";
  mac = "52:54:00:6d:59:8f";

  memory = 16;
  hardened = false;

  # PSVR2 (054c:0cde)
  usb = [ { vendor = 1356; product = 3294; } ];
}
