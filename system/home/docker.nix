{ ... }:
{
  virtualisation.docker = { # rootful so `docker compose` works for the docker group
    enable = true;
    autoPrune = {
      enable = true;
      dates = "weekly";
      flags = [ "--all" ];
    };
  };

  # Discovery's failed NVIDIA module loads while VFIO owns the GPU trigger the
  # upstream udev restart rule in a loop. Refresh CDI after dgpu-enable.
  hardware.nvidia-container-toolkit.enable = true;
  systemd.services.nvidia-container-toolkit-cdi-generator.unitConfig.ConditionPathExistsGlob =
    "/sys/bus/pci/drivers/nvidia/*:*";
}
