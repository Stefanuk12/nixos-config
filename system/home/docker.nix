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

  # The CDI spec is empty at boot (dGPU on vfio-pci); after dgpu-enable restart
  # nvidia-container-toolkit-cdi-generator.
  hardware.nvidia-container-toolkit.enable = true;
}
