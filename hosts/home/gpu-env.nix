# The Vulkan loader opens every visible ICD, so a Chromium app that sees nvidia_icd.json pins the
# dGPU's render node and blocks the rmmod in dgpu-disable. Desktop apps get mesa only; games opt in.
let
  hw = import ./hardware-profile.nix;

  mesaEgl = "/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json";
  nvidiaEgl = "/run/opengl-driver/share/glvnd/egl_vendor.d/10_nvidia.json";

  mesaVk = builtins.concatStringsSep ":" [
    "/run/opengl-driver/share/vulkan/icd.d/radeon_icd.x86_64.json"
    "/run/opengl-driver-32/share/vulkan/icd.d/radeon_icd.i686.json"
  ];
  nvidiaVk = builtins.concatStringsSep ":" [
    "/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json"
    "/run/opengl-driver-32/share/vulkan/icd.d/nvidia_icd.json"
  ];

  dgpu = {
    __EGL_VENDOR_LIBRARY_FILENAMES = "${nvidiaEgl}:${mesaEgl}";
    VK_DRIVER_FILES = "${nvidiaVk}:${mesaVk}";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    __NV_PRIME_RENDER_OFFLOAD = "1";
    __NV_PRIME_RENDER_OFFLOAD_PROVIDER = "NVIDIA-G0";
    __VK_LAYER_NV_optimus = "NVIDIA_only";
    # ICD order isn't enough: mesa's device-select layer puts the compositor's iGPU at index 0, and
    # apps that take the first device land there (SteamVR's 496).
    MESA_VK_DEVICE_SELECT = builtins.head hw.dgpu.deviceIds;
  };

  # The dGPU is usually on vfio-pci, and __GLX_VENDOR_LIBRARY_NAME=nvidia with no bound card fails
  # instead of falling back. An unmatched glob stays literal, so [ -e ] is false and the iGPU is used.
  preferDgpu = ''
    for _dgpu in /sys/bus/pci/drivers/nvidia/0000:*; do
      if [ -e "$_dgpu" ]; then
    ${builtins.concatStringsSep "\n" (
      map (n: "    export ${n}=${dgpu.${n}}") (builtins.attrNames dgpu)
    )}
        break
      fi
    done
  '';
in
{
  inherit preferDgpu;

  dgpuEgl = dgpu.__EGL_VENDOR_LIBRARY_FILENAMES;

  # Monado's direct mode needs the headset's GPU to be the only Vulkan device it sees.
  dgpuOnly.VK_DRIVER_FILES = nvidiaVk;

  igpu = {
    __EGL_VENDOR_LIBRARY_FILENAMES = mesaEgl;
    VK_DRIVER_FILES = mesaVk;
    __GLX_VENDOR_LIBRARY_NAME = "mesa";
  };

  onDgpu =
    pkgs: pkg:
    pkgs.symlinkJoin {
      name = "${pkg.pname or pkg.name}-dgpu";
      paths = [ pkg ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        for bin in "$out"/bin/*; do
          [ -x "$bin" ] || continue
          wrapProgram "$bin" --run ${pkgs.lib.escapeShellArg preferDgpu}
        done
      '';
    };
}
