# GPU-passthrough Windows VMs. They share CPU pinning, the dGPU, /dev/kvmfr0 and (by default) nvram, so never run two at once.

{ config, pkgs }:

let
  pinning = import ./pinning.nix;
  hw = import ../../../../../../hosts/home/hardware-profile.nix;
in

{ name
, uuid
, diskFile
, serial
, mac
, varsPath ? /var/lib/libvirt/qemu/nvram/win11_VARS.fd
, memory ? 8
, hugepages ? { enable = true; size = 2; unit = "M"; }
, evdev ? [ ]                                             # see win11-base for the shape
, hardened ? true                                        # false = VR profile (Hyper-V on, hypervisor visible, stock qemu + OVMF for SteamVR)
, usb ? [ ]
}:

{
  inherit name uuid memory hugepages evdev;
  usb = { devices = usb; };

  cpu = {
    cores = 6;
    threads = 2;
    clusters = 1;
    pinTo = pinning.vmCores;
    hostCores = pinning.hostCores;
    features = {
      require = [ "svm" "topoext" "invtsc" ];
      # The hypervisor bit and spectre MSRs leak virt context.
      disable = if hardened then [
        "vmx-vnmi" "hypervisor"
        "ssbd" "amd-ssbd" "virt-ssbd"
        "rdpid"
      ] else [ ];
    };
  };

  # AutoVirt's OVMF hard-codes the spoofed host-bridge ID (0x14d8) and dead-loops in PlatformPei
  # on stock QEMU's genuine Q35 (0x29c0), so stock QEMU gets stock OVMF.
  firmware = if hardened then {
    code = "${config.barelyMetal.ovmfPackage}/FV/OVMF_CODE.fd";
    # The store vars carry no host Secure Boot keys; the activation injects them.
    varsTemplate = config.barelyMetal.ovmfVarsPath;
    inherit varsPath;
    secureBoot = true;
  } else {
    code = "${pkgs.OVMFFull.fd}/FV/OVMF_CODE.fd";
    varsTemplate = "${pkgs.OVMFFull.fd}/FV/OVMF_VARS.ms.fd";
    inherit varsPath;
    secureBoot = true;
  };

  hardening = {
    enable = hardened;
    emulator = pkgs.lib.getExe' config.barelyMetal.qemuPackage "qemu-system-x86_64";
    smbios = config.barelyMetal.smbiosBinPath;
    acpiTable = "${config.barelyMetal.acpiTablesPackage}/spoofed_devices.aml";
  };

  disks = [{
    file = diskFile;
    format = "qcow2";
    inherit serial;
    boot = 1;
  }];

  cdroms = [{
    file = "${config.barelyMetal.guestScriptsIsoPackage}";
  }];

  gpu = {
    addresses = [
      { bus = hw.dgpu.busInt; slot = 0; function = 0; }
      { bus = hw.dgpu.busInt; slot = 0; function = 1; }
    ];
    # With video=none OVMF hangs in enumeration unless it can run the card's GOP. Re-dump on a swap:
    #   echo 1 > /sys/bus/pci/devices/0000:01:00.0/rom; cat rom > vbios.rom; echo 0 > rom
    romFile = "${../../vbios-rtx5080.rom}";
  };

  lookingGlass = {
    enable = true;
    memSize = 268435456;
  };

  network = {
    bridge = "br0";
    inherit mac;
    model = "e1000e";
    pciBus = 10;
  };

  audio = {
    backend = "pipewire";
    uid = 1000;
  };

  tpm = true;
  spice = true;

  governor = {
    enable = true;
    active = "performance";
    restore = "schedutil";
  };
}
