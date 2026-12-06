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
}
