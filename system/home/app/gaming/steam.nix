{ inputs, pkgs, ... }:

let
  gpuEnv = import ../../../../hosts/home/gpu-env.nix;
  sls = inputs.sls-steam.packages.${pkgs.stdenv.hostPlatform.system}.sls-steam;
in
{
  powerManagement.cpuFreqGovernor = "performance"; # powersave drops frames mid-game

  # No capSysNice: Steam's bwrap sets no_new_privs, so the setcap wrapper dies with
  # "failed to inherit capabilities" when used as a launch option.
  programs.gamescope.enable = true;

  programs.gamemode = {
    enable = true;
    # Confining games to the V-Cache CCD makes Wine fail all-core SetThreadAffinityMask (Elden Ring).
    settings.cpu.pin_cores = "no";
  };

  programs.steam = {
    enable = true;

    # Games inherit the FHS env, so no per-appid launch options are needed.
    package = pkgs.steam.override {
      extraProfile = gpuEnv.preferDgpu;
      # Accelerated web views do a GPU readback per overlay frame, which crawls while a game is running.
      # Remove once ValveSoftware/steam-for-linux#13513 is fixed.
      extraArgs = "-cef-disable-gpu";
      extraEnv.LD_AUDIT = "${sls}/library-inject.so:${sls}/SLSsteam.so";
    };

    # gamescope's WSI layer must be inside the FHS env, or games under gamescope see no HDR surface.
    extraPackages = [ pkgs.gamescope-wsi ];

    # Valve's Protons ship no winewayland, so PROTON_ENABLE_WAYLAND=1 is a no-op on them.
    extraCompatPackages = [ pkgs.proton-ge-bin ];

    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    gamescopeSession.enable = true;
    localNetworkGameTransfers.openFirewall = true;
  };
}
