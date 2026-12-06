{ ... }:

{
  boot.kernelModules = [ "thunderbolt-net" ];

  services.hardware.bolt.enable = true;

  # Point-to-point link to the laptop; no DHCP.
  networking.interfaces.thunderbolt0.ipv4.addresses = [
    {
      address = "10.10.10.1";
      prefixLength = 24;
    }
  ];

  # NetworkManager would autoconnect a DHCP profile and drop the static address.
  networking.networkmanager.unmanaged = [ "thunderbolt0" ];
}
