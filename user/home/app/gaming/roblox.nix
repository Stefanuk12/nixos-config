{ pkgs, ... }:

let
  # Flatpak mounts the NVIDIA userspace only if this branch matches the host driver exactly
  # (hardware.nvidia.package = nvidiaPackages.stable); otherwise Sober lands on the iGPU.
  nvidiaGl =
    "org.freedesktop.Platform.GL.nvidia-"
    + builtins.replaceStrings [ "." ] [ "-" ] pkgs.linuxPackages.nvidiaPackages.stable.version
    + "//1.4";
in
{
  services.flatpak.packages = [
    "org.vinegarhq.Sober"
    nvidiaGl
  ];

  # Rich Presence.
  services.flatpak.overrides."org.vinegarhq.Sober".Context.filesystems = [
    "xdg-run/app/com.discordapp.Discord:create"
    "xdg-run/discord-ipc-0"
  ];

  # Sober is Vulkan-only, so the optimus layer picks the card; inert (iGPU fallback) while the dGPU is on vfio.
  services.flatpak.overrides."org.vinegarhq.Sober".Environment = {
    __NV_PRIME_RENDER_OFFLOAD = "1";
    __VK_LAYER_NV_optimus = "NVIDIA_only";
  };

  home.packages = [ pkgs.vinegar ];
}
