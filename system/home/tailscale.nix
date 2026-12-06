{ ... }:

{
  services.tailscale.enable = true;

  # Enrol once with `sudo tailscale up`.
  networking.firewall.trustedInterfaces = [ "tailscale0" ];
}
