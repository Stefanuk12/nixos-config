{ pkgs, ... }:

{
  home.packages = with pkgs; [
    jq
    python3
    imagemagick
    psmisc # killall
    lm_sensors # sensors
    gettext # envsubst
    trash-cli
    nload
  ];
}
