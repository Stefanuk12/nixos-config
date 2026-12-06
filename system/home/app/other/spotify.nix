{ ... }:

# The package is in Home Manager (spicetify.nix); only the Connect discovery ports need root.
{
  networking.firewall.allowedTCPPorts = [ 57621 ];
  networking.firewall.allowedUDPPorts = [ 5353 ];
}
