{
  pkgs,
  inputs,
  config,
  lib,
  ...
}:

{
  # As a br0 port eno1 must be unmanaged, else NM pulls it out and the bridge loses uplink.
  networking.interfaces.eno1.useDHCP = false;
  # On the port, not br0. Needs "Power On by PCIe" and ErP/Deep Sleep off in the BIOS.
  networking.interfaces.eno1.wakeOnLan.enable = true;
  networking.networkmanager.unmanaged = [
    "eno1"
    # Uncabled Realtek RTL8126; NM keeps autoconnecting it otherwise. By MAC: udev picks its name.
    "mac:a0:ad:9f:59:4f:18"
  ];
  networking.interfaces.br0.useDHCP = true;
  # The v6 RA alone would satisfy network-online, but the only DNS server (Pi-hole) is v4-only.
  networking.dhcpcd.wait = "ipv4";
  networking.bridges = {
    "br0" = {
      interfaces = [ "eno1" ];
    };
  };

  virtualisation.libvirtd.allowedBridges = [
    "nm-bridge"
    "virbr0"
    "br0"
  ];

  networking.firewall.interfaces.br0 = {
    allowedTCPPorts = [
      33882
      # roblox-executor-mcp's bridge: unauthenticated arbitrary Lua, so br0 only, never WAN.
      16384
    ];
    allowedTCPPortRanges = [
      {
        from = 1714;
        to = 1764;
      }
    ];
    allowedUDPPortRanges = [
      {
        from = 1714;
        to = 1764;
      }
    ];
  };
}
