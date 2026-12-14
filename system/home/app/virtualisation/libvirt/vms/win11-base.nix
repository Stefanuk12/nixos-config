{ config, pkgs }:

let
  hw = import ../../../../../../hosts/home/hardware-profile.nix;
in
import ../lib/mkGamingVM.nix { inherit config pkgs; } {
  name = "win11-base";
  uuid = "cad4ffc1-bd63-4faa-b0af-9f6740589f32";
  diskFile = /var/lib/libvirt/images/win11-base.qcow2;
  serial = "ECFE037C590CE21A24AE";
  mac = "52:54:3a:20:c8:5d";

  memory = 16;

  # For when Looking Glass Host isn't on the guest yet.
  # Only the device that sees Ctrl+Ctrl may be grab-all: QEMU's toggle carries over to the
  # devices without grab-all and skips any other grab-all one.
  evdev = [ { dev = hw.input.keyboard; grab = "all"; grabToggle = "ctrl-ctrl"; repeat = true; } ]
    ++ map (dev: { inherit dev; repeat = true; }) hw.input.keyboardExtra
    ++ [ { dev = hw.input.mouse; } ];
}
