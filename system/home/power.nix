{ lib, pkgs, ... }:

{
  # noctalia's battery and power-profile widgets read these.
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  # power-profiles-daemon has no persistence or default option and always boots "balanced".
  systemd.services.power-profile-performance = {
    description = "Pin the power profile to performance";
    after = [ "power-profiles-daemon.service" ];
    wants = [ "power-profiles-daemon.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe' pkgs.power-profiles-daemon "powerprofilesctl"} set performance";
    };
  };
}
