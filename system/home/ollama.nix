{ pkgs, ... }:
{
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
  };

  # Don't start if the 5080 is on VFIO (same guard as CDI generator)
  systemd.services.ollama.unitConfig.ConditionPathExistsGlob =
    "/sys/bus/pci/drivers/nvidia/*:*";
}
