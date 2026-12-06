{
  pkgs,
  inputs,
  lib,
  ...
}:

let
  hw = import ../../../../../hosts/home/hardware-profile.nix;
in
{
  imports = [
    inputs.barely-metal.nixosModules.default
    inputs.nixos-facter-modules.nixosModules.facter
  ];

  facter.reportPath = ./facter.json;
  # NM owns addressing; facter's per-NIC .link files pinned the unused Realtek as "eth0".
  facter.detected.dhcp.interfaces = [ ];

  barelyMetal = {
    # Wanted for the firmware/SMBIOS/Secure Boot activation only; VMs opt into qemuPackage per-VM.
    enable = true;
    setDefaultQemuPackage = false;
    network.randomizeMac = false;

    # autoDetectDrivers would blacklist nvidia, which dgpu-enable must still bind.
    vfio = {
      enable = true;
      pciIds = hw.dgpu.deviceIds;
      autoDetectDrivers = false;
      amdVendorReset = false;
    };

    probeData = builtins.fromJSON (builtins.readFile ./probe.json);

    users = [ "stefan" ];

    spoofing.bootLogo = ./boot-logo.bmp;

    lookingGlass = {
      enable = true;
      user = "stefan";
      group = "kvm";
      shmSize = 256;
      spoofKvmfrIds = false;
    };
  };

  virtualisation.libvirtd.qemu.runAsRoot = true;
  virtualisation.libvirtd.qemu.verbatimConfig = lib.mkForce ''
    cgroup_device_acl = [
      "/dev/kvmfr0",
      "/dev/null",
      "/dev/kvm",
      "/dev/full",
      "/dev/zero",
      "/dev/random",
      "/dev/urandom",
      "/dev/ptmx",
      "/dev/kqemu",
      "/dev/rtc"
    ]
  '';
}
