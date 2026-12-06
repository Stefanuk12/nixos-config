{ ... }:

{
  services.sunshine = {
    enable = true;
    # KMS capture: the only backend that sees Hyprland and keeps streaming once the session is locked.
    capSysAdmin = true;
    # tailscale0 is already trusted; opening globally would expose pairing and :47990 to the whole LAN.
    openFirewall = false;
    autoStart = true;
  };

  # The user service above only starts after a local login; this covers cold boots. Tailnet-only:
  # its 47924-47950 block isn't in the br0 rules below.
  services.sunshineGreeter.enable = true;

  # The Apple TV can't join the tailnet.
  networking.firewall.interfaces.br0 = {
    allowedTCPPorts = [ 47984 47989 47990 48010 ];
    allowedUDPPorts = [ 47998 47999 48000 48002 48010 ];
  };

  # `settings` is deliberately unset: a rendered config file stops the web UI saving, which pairing needs.

  # The module leaves uinput group membership to the caller; without it every key and click is ignored.
  users.users.stefan.extraGroups = [ "uinput" ];
}
