{
  config,
  lib,
  pkgs,
  hostName,
  ...
}:
let
  timeZone = "Europe/London";
  locale = "en_GB.UTF-8";
  systemSettings = config.systemSettings;
  hw = import ./hardware-profile.nix;
in
{
  imports = [
    ./hardware-configuration.nix
    ../../system/common/font.nix
    ../../system/common/settings.nix
    ../../system/${hostName}
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = lib.mkDefault hostName;
  networking.networkmanager.enable = true;

  # Every interface is an externally-managed bridge, so without a check URI NetworkManager
  # reports "limited" connectivity and Spotify and friends go offline.
  environment.etc."NetworkManager/conf.d/connectivity.conf".text = ''
    [connectivity]
    uri=http://nmcheck.gnome.org/check_network_status.txt
    interval=300
  '';

  time.timeZone = lib.mkDefault timeZone;

  i18n.defaultLocale = lib.mkDefault locale;

  console.useXkbConfig = true;

  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    wireplumber.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;
  };
  # wineasio mlockall()s FL Studio, so with the 8 MiB default every later thread stack fails to
  # map and pipewire-jack can't start. Set on the system manager too: user@ inherits its hard cap.
  systemd.settings.Manager.DefaultLimitMEMLOCK = "infinity";
  systemd.user.settings.Manager.DefaultLimitMEMLOCK = "infinity";

  # Without "nvidia" here hardware.nvidia is inert and dgpu-enable leaves the card driverless.
  services.xserver.videoDrivers = [ "amdgpu" "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    nvidiaSettings = true;
    powerManagement.enable = false;
    open = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
 
    prime = {
      offload.enable = true;
      offload.enableOffloadCmd = true;
      amdgpuBusId = hw.igpu.primeBusId;
      nvidiaBusId = hw.dgpu.primeBusId;
    };  
  };

  users.users.stefan = {
    shell = pkgs.zsh;
    isNormalUser = true;
    extraGroups = [ "wheel" "docker" ];
    openssh.authorizedKeys.keys = [
      systemSettings.sshKeys."stefan@home"
    ];
  };

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # At the defaults (32 jobs × 32 threads) local C++ builds exhaust RAM and the OOM killer takes
  # out the Hyprland session instead of cc1plus.
  nix.settings.max-jobs = 4;
  nix.settings.cores = 8;
  # Builders inherit this, so any OOM that still happens lands on a build, not the desktop.
  systemd.services.nix-daemon.serviceConfig.OOMScoreAdjust = 1000;
  # hydenix forced 25.05; lowering it would silently change service defaults.
  system.stateVersion = "25.05";
}
