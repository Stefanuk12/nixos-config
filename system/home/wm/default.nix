{ lib, pkgs, ... }:

let
  hw = import ../../../hosts/home/hardware-profile.nix;
in
{
  imports = [
    ./hyprland.nix
    ./login.nix
    ./gpu_session.nix
    ./sunshine_greeter.nix
  ];

  services.udev.packages = lib.singleton (
    pkgs.writeTextFile {
      name = "gpu-symlinks";
      text = ''
        KERNEL=="card*", KERNELS=="${hw.dgpu.pciAddr}", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", SYMLINK+="dri/rtx5080"
        KERNEL=="card*", KERNELS=="${hw.igpu.pciAddr}", SUBSYSTEM=="drm", SUBSYSTEMS=="pci", SYMLINK+="dri/amd-igpu"
      '';
      destination = "/etc/udev/rules.d/70-gpu-symlinks.rules";
    }
  );

  # The iGPU scans out every dGPU game frame; on `auto` amdgpu oscillates between 600MHz and 100%
  # busy, which stutters at high refresh rates.
  systemd.services.igpu-performance = {
    description = "Pin the iGPU to its top DPM state";
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/sys/bus/pci/devices/${hw.igpu.pciAddr}/power_dpm_force_performance_level";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "igpu-performance" ''
        echo high > /sys/bus/pci/devices/${hw.igpu.pciAddr}/power_dpm_force_performance_level
      '';
    };
  };

  services.xserver.enable = true;
  services.xserver.xkb.extraLayouts.iso_us = {
    description = "US with ISO keys";
    languages = [ "eng" ];
    symbolsFile = pkgs.writeText "iso_us" ''
      xkb_symbols "intl" {
        include "us(basic)"
        key <BKSL> {[ numbersign, asciitilde ]};
        key <LSGT> {[ backslash, bar ]};
      };
    '';
  };
}
