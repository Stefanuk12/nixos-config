{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.virtualisation.libvirt.vpnNetworks;
  guests = import ./lib/guests.nix { inherit config pkgs inputs; };
  domains = lib.mapAttrs (_: vm: import ./lib/mkWindowsVM.nix vm) guests.windows
    // lib.mapAttrs (_: vm: vm.domain) guests.macOS;
  networks = builtins.attrValues cfg;
  unique = values: builtins.length (lib.unique values) == builtins.length values;
  subnetIds = lib.concatMap (net: [ net.subnetId (net.subnetId + 1) ]) networks;
  generated = lib.mapAttrsToList mkNetwork cfg;

  mkNetwork = name: net:
    let
      bridge = net.bridge;
      prefix = "192.168.${toString net.subnetId}";
      transit = "192.168.${toString (net.subnetId + 1)}";
      subnet = "${prefix}.0/24";
      hostAddress = "${prefix}.1";
      gateway = "${prefix}.2";
      guestAddress = "${prefix}.10";
      hostVeth = "${net.interfacePrefix}-host";
      guestVeth = "${net.interfacePrefix}-guest";
      tunnel = "${name}0";
      dnsService = "${net.servicePrefix}-dns";
      table = lib.replaceStrings [ "-" ] [ "_" ] net.servicePrefix;
      interfaces = domains.${net.vm}.devices.interface;
      mac = (builtins.head interfaces).mac.address;
      guardRules = pkgs.writeText "${net.servicePrefix}-guard.nft" ''
        add table inet ${table}
        flush table inet ${table}
        table inet ${table} {
          chain forward {
            type filter hook forward priority -300; policy accept;
            iifname "${bridge}" oifname != "${bridge}" counter drop
            oifname "${bridge}" iifname != "${bridge}" counter drop
          }
          chain input {
            type filter hook input priority -300; policy accept;
            iifname "${bridge}" ct state established,related accept
            ${lib.concatMapStrings (r: ''
              iifname "${bridge}" ip saddr ${guestAddress} meta l4proto { ${lib.concatStringsSep ", " r.protocols} } th dport ${toString r.from}-${toString r.to} accept
            '') net.hostPortRanges}
            iifname "${bridge}" counter drop
          }
        }
      '';
      dnsConfig = pkgs.writeText "${net.servicePrefix}-dnsmasq.conf" ''
        interface=${guestVeth}
        bind-interfaces
        pid-file=
        listen-address=${gateway}
        resolv-file=/etc/netns/${name}/resolv.conf
        domain-needed
        bogus-priv
        dhcp-authoritative
        dhcp-range=${guestAddress},${guestAddress},255.255.255.0,12h
        dhcp-host=${mac},${guestAddress}
        dhcp-ignore=tag:!known
        dhcp-option=option:router,${gateway}
        dhcp-option=option:dns-server,${gateway}
        dhcp-option=option:mtu,${toString net.mtu}
        dhcp-leasefile=/var/lib/${dnsService}/dnsmasq.leases
      '';
    in
    {
      assertions = [
        {
          assertion = domains ? ${net.vm}
            && builtins.length (domains.${net.vm}.devices.interface or []) == 1;
          message = "VM VPN '${name}' requires a registered VM with exactly one XML network interface.";
        }
        {
          assertion = builtins.all (other:
            other == name || !(builtins.elem
              (lib.concatStringsSep "." (lib.take 3 (lib.splitString "." config.vpnNamespaces.${other}.bridgeAddress)))
              [ prefix transit ])
          ) (builtins.attrNames config.vpnNamespaces);
          message = "VM VPN '${name}' subnets overlap another VPN namespace.";
        }
      ];

      networking.networkmanager.unmanaged = [ bridge "${name}-br" ];
      networking.interfaces.${bridge} = {
        useDHCP = false;
        ipv4.addresses = [{ address = hostAddress; prefixLength = 24; }];
      };
      networking.bridges.${bridge}.interfaces = [ ];
      networking.dhcpcd.denyInterfaces = [ bridge "${name}-br" ];
      virtualisation.libvirtd.allowedBridges = [ bridge ];
      boot.kernel.sysctl."net.ipv6.conf.${bridge}.disable_ipv6" = 1;
      # Keep this guard on firewall stop as well; an absent tunnel must never expose the host uplink.
      networking.firewall.extraCommands = ''
        ${pkgs.nftables}/bin/nft -f ${guardRules}
      '';
      # The guard only narrows the main firewall; the ports must still be opened there.
      networking.firewall.interfaces.${bridge} = lib.genAttrs [ "allowedTCPPortRanges" "allowedUDPPortRanges" ] (opt:
        map (r: { inherit (r) from to; })
          (lib.filter (r: lib.elem (if opt == "allowedTCPPortRanges" then "tcp" else "udp") r.protocols) net.hostPortRanges));
      systemd.services."${bridge}-netdev" = {
        requires = [ "firewall.service" ];
        after = [ "firewall.service" ];
      };

      services.pia-confinement.tunnels.${name} = {
        inherit (net) region;
        # A refresh resets every connection in the guest, so only refresh while it is off.
        inUseCheck = "${pkgs.libvirt}/bin/virsh -c qemu:///system domstate ${lib.escapeShellArg domains.${net.vm}.name} 2>/dev/null | grep -qxE 'running|paused|blocked|pmsuspended'";
      };
      systemd.services."pia-wg-gen-${name}" = {
        requires = [ config.rbw-fetch.secrets.pia-creds.serviceName ];
        after = [ config.rbw-fetch.secrets.pia-creds.serviceName ];
      };
      # Windows domains never restart on a definition change, so a VM that was running when it
      # was put on this network keeps its old NIC, and the open internet, until a cold boot.
      # Move the live NIC over, or cut its link if libvirt won't. A list, so networks merge.
      systemd.services.nixvirt.serviceConfig.ExecStartPost = [
        (toString (pkgs.writeShellScript "${net.servicePrefix}-live-nic" ''
          PATH=${lib.makeBinPath [ pkgs.libvirt pkgs.gawk pkgs.coreutils ]}
          dom=${lib.escapeShellArg domains.${net.vm}.name}
          case "$(virsh -c qemu:///system domstate "$dom" 2>/dev/null)" in
            running*|paused*|blocked*|pmsuspended*) ;;
            *) exit 0 ;;
          esac
          read -r live model < <(virsh -c qemu:///system domiflist "$dom" \
            | awk -v mac=${mac} 'tolower($5) == tolower(mac) { print $3, $4 }') || true
          if [ "$live" = ${bridge} ]; then exit 0; fi
          xml=$(mktemp)
          trap 'rm -f "$xml"' EXIT
          printf "<interface type='bridge'><mac address='%s'/><source bridge='%s'/><model type='%s'/></interface>\n" \
            ${mac} ${bridge} "''${model:-e1000e}" > "$xml"
          if virsh -c qemu:///system update-device "$dom" "$xml" --live; then
            echo "$dom: moved the live NIC from ''${live:-?} to ${bridge}"
          else
            virsh -c qemu:///system domif-setlink "$dom" ${mac} down || true
            echo "$dom: running on ''${live:-?} instead of ${bridge}; link cut until it is restarted" >&2
          fi
        ''))
      ];
      vpnNamespaces.${name} = {
        namespaceAddress = "${transit}.2";
        bridgeAddress = "${transit}.1";
        namespaceAddressIPv6 = "${net.transitIPv6Prefix}::2";
        bridgeAddressIPv6 = "${net.transitIPv6Prefix}::1";
      };
      systemd.services.${name} = {
        requires = [ "firewall.service" "network-addresses-${bridge}.service" ];
        after = [ "firewall.service" "network-addresses-${bridge}.service" ];
        path = with pkgs; [ iproute2 iptables procps ];
        postStart = ''
          set -eu
          ip netns exec ${name} sysctl -qw net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1
          ip netns exec ${name} sysctl -qw net.ipv4.ip_forward=1
          ip -6 addr flush dev ${name}-br scope global
          ip link add ${hostVeth} type veth peer name ${guestVeth} netns ${name}
          ip link set ${hostVeth} master ${bridge}
          ip link set ${hostVeth} up
          ip -n ${name} link set ${guestVeth} address ${net.gatewayMac}
          ip -n ${name} addr add ${gateway}/24 dev ${guestVeth}
          ip -n ${name} link set ${guestVeth} up
          ip -n ${name} link set ${tunnel} mtu ${toString net.mtu}
          ip netns exec ${name} iptables -A INPUT -i ${guestVeth} -p udp --dport 67 -j ACCEPT
          ip netns exec ${name} iptables -A INPUT -i ${guestVeth} -s ${subnet} -p udp --dport 53 -j ACCEPT
          ip netns exec ${name} iptables -A INPUT -i ${guestVeth} -s ${subnet} -p tcp --dport 53 -j ACCEPT
          ip netns exec ${name} iptables -A FORWARD -i ${guestVeth} -o ${tunnel} -s ${subnet} -j ACCEPT
          ip netns exec ${name} iptables -A FORWARD -i ${tunnel} -o ${guestVeth} -d ${subnet} \
            -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
          ip netns exec ${name} iptables -t nat -A POSTROUTING -s ${subnet} -o ${tunnel} -j MASQUERADE
          ip netns exec ${name} iptables -t mangle -A FORWARD -i ${guestVeth} -o ${tunnel} -p tcp \
            --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
        '';
      };
      systemd.services.${dnsService} = {
        description = "DHCP and VPN-only DNS for ${net.vm}";
        wantedBy = [ "${name}.service" ];
        bindsTo = [ "${name}.service" ];
        after = [ "${name}.service" ];
        serviceConfig = {
          Type = "simple";
          DynamicUser = true;
          AmbientCapabilities = [ "CAP_NET_ADMIN" "CAP_NET_BIND_SERVICE" "CAP_NET_RAW" ];
          CapabilityBoundingSet = [ "CAP_NET_ADMIN" "CAP_NET_BIND_SERVICE" "CAP_NET_RAW" ];
          NetworkNamespacePath = "/run/netns/${name}";
          ExecStart = "${pkgs.dnsmasq}/bin/dnsmasq --keep-in-foreground --conf-file=${dnsConfig}";
          StateDirectory = dnsService;
          Restart = "on-failure";
          RestartSec = "2s";
        };
      };
    };
in
{
  options.virtualisation.libvirt.vpnReservedSubnetIds = lib.mkOption {
    type = lib.types.listOf (lib.types.ints.between 0 255);
    default = [ ];
    description = "Third octets of 192.168.x.0/24 networks that VM VPN subnets must not use.";
  };

  options.virtualisation.libvirt.vpnNetworks = lib.mkOption {
    default = { };
    description = "Independent fail-closed PIA networks, keyed by tunnel namespace.";
    type = lib.types.attrsOf (lib.types.submodule ({ name, config, ... }: {
      options = {
        vm = lib.mkOption {
          type = lib.types.str;
          description = "Registered VM to attach to this VPN instead of its normal network.";
        };
        subnetId = lib.mkOption {
          type = lib.types.ints.between 1 253;
          description = "Third octet of the guest /24; the next /24 is reserved for tunnel transit.";
        };
        region = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "uk";
          description = "PIA region, or null for lowest latency.";
        };
        bridge = lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z0-9_-]{1,15}";
          default = "${name}-vm";
          description = "Host bridge for the guest.";
        };
        interfacePrefix = lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z0-9_-]{1,9}";
          default = name;
          description = "Prefix for the host/guest veth pair.";
        };
        servicePrefix = lib.mkOption {
          type = lib.types.strMatching "[a-zA-Z][a-zA-Z0-9_-]*";
          default = name;
          description = "Prefix for DHCP/DNS state and the firewall table.";
        };
        gatewayMac = lib.mkOption {
          type = lib.types.strMatching "([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}";
          default = "02:00:00:${lib.fixedWidthString 2 "0" (lib.toHexString config.subnetId)}:00:02";
          description = "Stable gateway MAC, retained across tunnel restarts.";
        };
        transitIPv6Prefix = lib.mkOption {
          type = lib.types.str;
          default = "fd93:9701:${lib.toHexString (config.subnetId + 1)}";
          description = "ULA prefix for the upstream namespace setup; IPv6 is disabled before guest attachment.";
        };
        mtu = lib.mkOption {
          type = lib.types.ints.between 1280 1420;
          default = 1420;
          description = "Tunnel MTU, also advertised to the guest through DHCP.";
        };
        hostPortRanges = lib.mkOption {
          type = lib.types.listOf (lib.types.submodule {
            options = {
              from = lib.mkOption { type = lib.types.port; };
              to = lib.mkOption { type = lib.types.port; };
              protocols = lib.mkOption {
                type = lib.types.nonEmptyListOf (lib.types.enum [ "tcp" "udp" ]);
                default = [ "tcp" "udp" ];
              };
            };
          });
          default = [ ];
          example = [ { from = 1714; to = 1764; } ];
          description = "Port ranges on the host the guest may connect to; everything else stays blocked.";
        };
      };
    }));
  };

  config = lib.mkIf (cfg != { }) {
    # The LAN (DHCP), libvirt's `network` and `default` networks (defined with virsh), Waydroid.
    virtualisation.libvirt.vpnReservedSubnetIds = [ 0 100 122 240 ];
    assertions = [
      {
        assertion = unique (map (net: net.vm) networks);
        message = "Each VM may belong to only one VPN network.";
      }
      {
        assertion = unique subnetIds;
        message = "VM VPN guest and transit /24 subnets must not overlap.";
      }
      {
        assertion = lib.intersectLists subnetIds config.virtualisation.libvirt.vpnReservedSubnetIds == [ ];
        message = "VM VPN subnets must avoid the reserved 192.168.{${lib.concatMapStringsSep "," toString (lib.unique config.virtualisation.libvirt.vpnReservedSubnetIds)}}.0/24 networks.";
      }
      {
        assertion = unique (lib.concatMap (name: [ cfg.${name}.bridge "${name}-br" "${cfg.${name}.interfacePrefix}-host" "${cfg.${name}.interfacePrefix}-guest" "veth-${name}-br" "veth-${name}" "${name}0" ]) (builtins.attrNames cfg))
          && unique (map (net: lib.replaceStrings [ "-" ] [ "_" ] net.servicePrefix) networks);
        message = "VM VPN bridge, interface, service and firewall identifiers must be unique.";
      }
    ] ++ lib.concatMap (net: net.assertions) generated;
    networking = lib.mkMerge (map (net: net.networking) generated);
    boot = lib.mkMerge (map (net: net.boot) generated);
    virtualisation.libvirtd.allowedBridges =
      lib.concatMap (net: net.virtualisation.libvirtd.allowedBridges) generated;
    services = lib.mkMerge (map (net: net.services) generated);
    systemd = lib.mkMerge (map (net: net.systemd) generated);
    vpnNamespaces = lib.mkMerge (map (net: net.vpnNamespaces) generated);
  };
}
