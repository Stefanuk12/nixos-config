{ lib, pkgs, ... }:

{
  imports = [ ./mt7927-bt.nix ];

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Name = "stefan_pc";
        # Loudspeaker: iOS hides the "Computer" class from its output picker.
        Class = "0x240414";
        Experimental = true;
        Discoverable = false;
        Pairable = true;
      };
      Policy = {
        AutoEnable = true;
      };
    };
  };

  services.pipewire.wireplumber.extraConfig = {
    "51-bluez-a2dp-sink" = {
      "monitor.bluez.properties" = {
        "bluez5.roles" = [
          "a2dp_sink"
          "hfp_ag"
          "hfp_hf"
        ];
        "bluez5.codecs" = [
          "sbc"
          "aac"
          "ldac"
          "aptx"
          "aptx_hd"
        ];
        "bluez5.autoswitch-profile" = true;
        "bluez5.enable-sbc-xq" = true;
      };
    };
  };

  # The rfkill device appears ~25s into boot, after bt-unblock has run.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="rfkill", ATTR{type}=="bluetooth", ATTR{soft}="0"
  '';

  # systemd-rfkill persists a soft block across reboots, overriding powerOnBoot/AutoEnable.
  systemd.services.bt-unblock = {
    description = "Clear persisted Bluetooth rfkill soft block on boot";
    after = [ "systemd-rfkill.service" ];
    wants = [ "systemd-rfkill.service" ];
    before = [ "bluetooth.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe' pkgs.util-linux "rfkill"} unblock bluetooth";
    };
  };

  systemd.services.bt-agent = {
    description = "Bluetooth agent for auto-pairing";
    after = [ "bluetooth.service" ];
    wants = [ "bluetooth.service" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${lib.getExe' pkgs.bluez-tools "bt-agent"} -c NoInputNoOutput";
      Restart = "on-failure";
    };
    wantedBy = [ "multi-user.target" ];
  };
}
