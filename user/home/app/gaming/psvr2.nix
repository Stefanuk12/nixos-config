{ inputs, pkgs, ... }:

let
  gpuEnv = import ../../../../hosts/home/gpu-env.nix;
  psvr2 = inputs.psvr2-toolkit.packages.${pkgs.stdenv.hostPlatform.system};

  # The session pins apps to mesa, which leaves the compositor on the iGPU and vkGetDrmDisplayEXT
  # failing; naming the connector skips the iGPU's card, which is offered for lease first.
  monado = pkgs.symlinkJoin {
    name = "monado-psvr2-wrapped";
    paths = [ pkgs.monado-psvr2 ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/monado-service \
        --set VK_DRIVER_FILES ${gpuEnv.dgpuOnly.VK_DRIVER_FILES} \
        --set XRT_COMPOSITOR_WAYLAND_CONNECTOR DP-3
    '';
  };

  # Per-app rather than via openvrpaths.vrpath, which psvr2-toolkit-install points at SteamVR.
  monado-run = pkgs.writeShellApplication {
    name = "monado-run";
    text = ''
      export XR_RUNTIME_JSON=${monado}/share/openxr/1/openxr_monado.json
      export VR_OVERRIDE=${pkgs.opencomposite}/lib/opencomposite
      # Must match the compositor's GPU, else vkImportSemaphoreFdKHR: VK_ERROR_UNKNOWN.
      export VK_DRIVER_FILES=${gpuEnv.dgpuOnly.VK_DRIVER_FILES}
      exec "$@"
    '';
  };
in
{
  imports = [ inputs.psvr2-toolkit.homeManagerModules.default ];

  # Fallback to SteamVR only: Monado doesn't see the Sense controllers.
  home.packages = [
    monado
    monado-run
  ];

  # Manual start: only works when the session came up with the dGPU bound, and it takes DP-3.
  systemd.user.services.monado = {
    Unit.Description = "Monado OpenXR runtime for the PSVR2";
    Service = {
      Type = "simple";
      ExecStart = "${monado}/bin/monado-service";
      # Exits if stdin isn't pollable.
      StandardInput = "null";
      Restart = "no";
    };
  };

  programs.psvr2-toolkit = {
    enable = true;

    # OpenVR clients must sit on the compositor's GPU, and Steam already launches SteamVR on the dGPU.
    playAreaSetup.package = gpuEnv.onDgpu pkgs psvr2.psvr2-unity-setup;

    steamvrSettings = {
      steamvr = {
        enableHomeApp = false;
        haveStartedTutorialForNativeChaperoneDriver = true;
        overlayRenderQuality_2 = 3;
        preferredRefreshRate = 120;
        showAdvancedSettings = true;
        showMirrorView = false;
        supersampleManualOverride = true;
      };
      # Sense controllers never show up while SteamVR's gamepad driver is on.
      driver_gamepad.enable = false;
      # The proximity sensor triggers standby within seconds, and a paused compositor eats input.
      power.pauseCompositorOnStandby = false;
    };
  };

  # vrcompositor's GPU can't be set here: it only inherits Steam's env (gpu-env's preferDgpu).
  programs.steam-launch-options.appLaunchOptions."250820" = "QT_QPA_PLATFORM=xcb %command%";
}
