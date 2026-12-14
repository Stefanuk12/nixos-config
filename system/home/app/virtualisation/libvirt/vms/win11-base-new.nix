{ config, pkgs }:

let
  hw = import ../../../../../../hosts/home/hardware-profile.nix;
  vm = import ../lib/mkGamingVM.nix { inherit config pkgs; } {
    name = "win11-base-new";
    uuid = "bbac92ca-839d-4fa5-b06a-f3c99c7a1f72";
    varsPath = /var/lib/libvirt/qemu/nvram/win11-base-new_VARS.fd;
    diskFile = /var/lib/libvirt/images/win11-base-new-compressed.qcow2;
    serial = "A54F22B0C87FBD544861";
    mac = "52:54:3a:2d:a0:41";
    # Only the device that sees Ctrl+Ctrl may be grab-all: QEMU's toggle carries over to the
    # devices without grab-all and skips any other grab-all one.
    evdev = [ { dev = hw.input.keyboard; grab = "all"; grabToggle = "ctrl-ctrl"; repeat = true; } ]
      ++ map (dev: { inherit dev; repeat = true; }) hw.input.keyboardExtra
      ++ [ { dev = hw.input.mouse; } ];
  };
  devices = (import ../lib/mkWindowsVM.nix vm).devices;
in
vm // {
  frozen = true;
  vpnNetworks.basevpn = {
    subnetId = 18;
    region = "uk";
  };
  lookingGlass.enable = false;
  spice = false;
  cdroms = [];
  extraDevices = {
    controller = builtins.filter (controller: controller.type != "virtio-serial") devices.controller;
    input = builtins.filter (input: input.type != "keyboard" || (input.bus or null) != "usb") devices.input;
  };
}
