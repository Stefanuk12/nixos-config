{ hostName, ... }:

let
  # wsdd needs both 3702 and 5357, or the host never appears in Explorer.
  sharePorts = {
    allowedTCPPorts = [
      445
      5357
    ];
    allowedUDPPorts = [ 3702 ];
  };
in
{
  services.samba = {
    enable = true;
    # Windows has had SMB1/Computer Browser off since 10 1709; wsdd replaces nmbd.
    nmbd.enable = false;

    settings = {
      global = {
        "server string" = "Linux PC";
        "workgroup" = "WORKGROUP";
        "server min protocol" = "SMB3_11";
        "hosts allow" = "192.168.0.0/24 10.10.10.0/24 127.0.0.1";
        "hosts deny" = "0.0.0.0/0";
        "map to guest" = "never";
      };

      Public = {
        path = "/home/stefan/Public";
        "valid users" = "stefan";
        writable = "yes";
        browseable = "yes";
        "create mask" = "0644";
        "directory mask" = "0755";
      };
    };
  };

  services.samba-wsdd = {
    enable = true;
    interface = "br0";
    hostname = hostName;
    workgroup = "WORKGROUP";
    openFirewall = false;
  };

  # The modules' openFirewall would also open 445 on the libvirt bridges, pia-br and container veths.
  networking.firewall.interfaces.br0 = sharePorts;
  networking.firewall.interfaces.thunderbolt0 = sharePorts;
}
