{ pkgs, ... }:

let
  gpuEnv = import ../../hosts/home/gpu-env.nix;
in
{
  home.sessionVariables = gpuEnv.igpu;

  # Launcher-started apps are user-manager scopes that never see hm-session-vars.sh; unpinned, a
  # Chromium app loads libEGL_nvidia, holds the dGPU's render node and blocks dgpu-disable.
  systemd.user.sessionVariables = gpuEnv.igpu;

  home.packages = [
    (pkgs.writeShellScriptBin "dgpu-run" ''
      ${gpuEnv.preferDgpu}
      exec "$@"
    '')
  ];
}
