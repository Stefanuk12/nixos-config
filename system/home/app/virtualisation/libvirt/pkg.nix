{
  pkgs,
  inputs,
  config,
  lib,
  ...
}:

{
  security.sudo.extraRules = [
    {
      groups = [ "libvirtd" ];
      commands = [
        {
          command = "/run/current-system/sw/bin/ddcutil -d 2 setvcp 60 0x0f";
          options = [
            "SETENV"
            "NOPASSWD"
          ];
        }
        {
          command = "/run/current-system/sw/bin/ddcutil -d 2 setvcp 60 0x11";
          options = [
            "SETENV"
            "NOPASSWD"
          ];
        }
      ];
    }
  ];

  users.groups.libvirtd.members = [
    "root"
    "stefan"
  ];
  users.groups.kvm.members = [
    "root"
    "stefan"
    "qemu-libvirtd"
  ];

  # libvirtd always burns its 30s drain wait ("Make forcefull daemon shutdown") on poweroff;
  # libvirt-guests has already stopped the guests by then.
  systemd.services.libvirtd.serviceConfig.TimeoutStopSec = "5s";

  virtualisation.libvirtd = {
    # Resume runs before login, so a guest with a session audio backend fails and takes
    # libvirt-guests down with it, leaving guests to be SIGKILLed at poweroff.
    onBoot = "ignore";
    onShutdown = "shutdown";
    shutdownTimeout = 60;
    parallelShutdown = 8;
  };

  # Upstream's TimeoutStopSec=0 lets a guest ignoring ACPI hold poweroff forever.
  systemd.services.libvirt-guests.serviceConfig.TimeoutStopSec = "75s";

  environment.systemPackages = with pkgs; [
    python313Packages.virt-firmware
    # Bootstraps a fresh OSX-KVM dir.
    inputs.osx-kvm.packages.${pkgs.stdenv.hostPlatform.system}.fetch-basesystem
  ];
}
