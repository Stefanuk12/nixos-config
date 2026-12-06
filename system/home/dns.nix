{ lib, ... }:

{
  # Only Pi-hole knows home-*.petrovic.foo; with the router's resolver alongside, Tailscale gets the
  # public Cloudflare answer. br0's DHCP is dhcpcd, not NM, so both are muted.
  networking.nameservers = [ "192.168.0.10" ];
  networking.networkmanager.dns = lib.mkForce "none";
  networking.dhcpcd.extraConfig = "nohook resolv.conf";

  # Cache, else Steam CDN bursts trip Pi-hole's rate limit and DNS goes down for minutes.
  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNSSEC = "false";
      LLMNR = "false";
    };
  };
}
