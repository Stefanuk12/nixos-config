{ config, pkgs }:

import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-rblx";
  uuid = "cad4ffc1-bd63-4faa-b0af-9f6740589f31";
  diskFile = /var/lib/libvirt/images/win11-rblx.qcow2;
  serial = "ECFE037C590CE21A24AE";
  # Must differ from win11-base's: both sit on br0.
  mac = "52:54:3a:20:c8:5e";
}
