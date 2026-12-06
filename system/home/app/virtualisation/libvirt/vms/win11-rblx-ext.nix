# Disk: `qemu-img create -f qcow2 -F qcow2 -b /var/lib/libvirt/images/win11-base-lg.qcow2 -o cluster_size=2M /var/lib/libvirt/images/win11-rblx-ext.qcow2`.

{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-rblx-ext";
  uuid = "e1d171fd-5f70-466b-8d4c-ca5a02c1bed9";
  varsPath = /var/lib/libvirt/qemu/nvram/win11-rblx-ext_VARS.fd;
  diskFile = /var/lib/libvirt/images/win11-rblx-ext.qcow2;
  serial = "A6D4CCEFC818C5EBC477";
  mac = "52:54:3a:e2:9a:06";
}
