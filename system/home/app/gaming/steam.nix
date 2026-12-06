{ inputs, pkgs, ... }:

let
  gpuEnv = import ../../../../hosts/home/gpu-env.nix;
  sls = inputs.sls-steam.packages.${pkgs.stdenv.hostPlatform.system}.sls-steam;
in
{
  environment.systemPackages = [
    pkgs.mangohud
    (gpuEnv.onDgpu pkgs pkgs.lutris)
  ];

  powerManagement.cpuFreqGovernor = "performance"; # powersave drops frames mid-game

  programs.gamescope = {
    enable = true;
    capSysNice = true;
  };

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
      extraEnv.LD_AUDIT = "${sls}/library-inject.so:${sls}/SLSsteam.so";
    };

    # Valve's Protons ship no winewayland, so PROTON_ENABLE_WAYLAND=1 is a no-op on them.
    extraCompatPackages = [ pkgs.proton-ge-bin ];

    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    gamescopeSession.enable = true;
    localNetworkGameTransfers.openFirewall = true;
  };
}
