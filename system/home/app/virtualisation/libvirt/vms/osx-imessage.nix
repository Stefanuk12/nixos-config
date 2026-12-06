# Runs Messages + mautrix-imessage (mac connector, via bbctl) for Beeper. Linux rustpush bridges
# fail: Apple rejects their emulated validation data (6004) for this identity.

{ inputs, pkgs, osxKvm, ... }:

let
  smbios = import (inputs.private + "/system/home/app/virtualisation/libvirt/vms/osx-imessage.nix");
  ocKvm = import ../lib/oc-kvm-fixes.nix;

  vm = (import ../lib/mkMacOSVM.nix { inherit pkgs osxKvm; }) {
    name = "osx-imessage";
    uuid = "3c1e7b52-8d4a-4f0e-b6a9-7e2d5c4b1a90";

    runtimeDir = "/home/stefan/Documents/OSX-iMessage";

    memory = 6144;
    currentMemory = 3072;
    balloon = true;
    sound = false;
    topology = { sockets = 1; cores = 2; threads = 1; };

    macAddress = smbios.romMac;

    profile = osxKvm.profiles.imac191 // {
      inherit smbios;
      bootArgs = "keepsyms=1 agdpmod=pikera npci=0x3000";
    };

    # No SPICE clipboard agent for macOS, so SSH in instead (needs Remote Login in the guest).
    portForwards = [
      { proto = "tcp"; from = 2222; guest = 22; host = "127.0.0.1"; }
    ];

    plistOverrides = {
      Booter.Quirks = ocKvm.booterQuirks;

      Kernel = {
        Quirks = {
          ProvideCurrentCpuInfo = true;
          PowerTimeoutKernelPanic = true;
        };
        Patch = [ ocKvm.iopciHotplugPatch ];
      };

      # Sample.plist's ru-RU:252 is already in NVRAM, so it must be deleted for this to land.
      NVRAM = {
        Add."7C436110-AB2A-4BBB-A880-FE41995C9F82"."prev-lang:kbd" = { _type = "data"; value = "ZW4tVVM6MA=="; };
        Delete."7C436110-AB2A-4BBB-A880-FE41995C9F82" = [ "boot-args" "prev-lang:kbd" ];
      };
      Misc.Security = {
        Vault = "Optional";
        # Apple Secure Boot rejects the Sonoma installer's kernel collection (no x86legacyap manifest).
        SecureBootModel = "Disabled";
        # Sample.plist's policy plus HFS+ (the installer). Still excludes ESPs so OpenCore's own
        # partition never becomes the default entry.
        ScanPolicy = 17761027;
      };
      # iMessage won't activate unless en0 is built-in; mkMacOSVM's virtio-net is at slot 6.
      DeviceProperties.Add."PciRoot(0x0)/Pci(0x6,0x0)"."built-in" = { _type = "data"; value = "AQ=="; };
    };
  };
in
{
  inherit (vm) domain configPlist;
  active = false;
}
