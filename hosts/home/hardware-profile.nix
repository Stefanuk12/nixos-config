# On a dGPU swap, update dgpu.* from `lspci -Dnn | grep -Ei 'vga|3d|display'`; everything else
# follows. CPU pinning lives in libvirt/lib/pinning.nix.
rec {
  # RTX 5080, bound to vfio-pci at boot; dgpu-enable hands it to the host.
  dgpu = {
    deviceIds = [ "10de:2c02" "10de:22e9" ]; # GPU + its HDMI/DP audio function
    busInt = 1; # libvirt <hostdev source address bus=...>, rendered as 0x01
    pciAddr = "0000:01:00.0";
    virshNode = "pci_0000_01_00_0";
    primeBusId = "PCI:1:0:0";
    lspciMatch = "NVIDIA"; # informational; the scripts also auto-detect
  };

  # 9950X3D iGPU, drives the host display.
  igpu = {
    pciAddr = "0000:7a:00.0";
    primeBusId = "PCI:122:0:0"; # 0x7a
    lspciMatch = "Granite Ridge";
  };

  # Host keyboard and mouse that VMs grab through evdev. by-id only: eventN shifts across reboots.
  # The keyboard exposes two interfaces that both report the full key set, so pass both.
  input = {
    # Typing (Ctrl included) arrives on if01; interface 0 stays quiet but is passed through too.
    keyboard = "/dev/input/by-id/usb-Razer_Razer_BlackWidow_V4_75_-if01-event-kbd";
    keyboardExtra = [ "/dev/input/by-id/usb-Razer_Razer_BlackWidow_V4_75_-event-kbd" ];
    mouse = "/dev/input/by-id/usb-Razer_Razer_Viper_V3_Pro-event-mouse";
  };
}
