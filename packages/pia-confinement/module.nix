{ piaSrc }:
{ config, lib, pkgs, ... }:

let
  cfg = config.services.pia-confinement;
  ns = cfg.namespace;

  sessionEnv = app: {
    HOME = "/home/${app.user}";
    XDG_RUNTIME_DIR = "/run/user/${toString app.uid}";
    WAYLAND_DISPLAY = app.waylandDisplay;
    DISPLAY = ":0";
    DBUS_SESSION_BUS_ADDRESS = "unix:path=/run/user/${toString app.uid}/bus";
  };

  # unitTest is a JS expression over `unit`, so callers can match a template's instances.
  manageUnitRule = user: unitTest: ''
    polkit.addRule(function(action, subject) {
      if (action.id != "org.freedesktop.systemd1.manage-units" ||
          subject.user != "${user}") {
        return;
      }
      var unit = action.lookup("unit");
      if (${unitTest}) {
        return polkit.Result.YES;
      }
    });
  '';

  regionFile = "/var/lib/pia/region";
  runtimeDir = "/run/pia";
  mkTunnel = { namespace, serviceName, stateName, confPath, settings, regionFile ? null, restartUnits ? [ ]
             , inUseCheck ? null, startAfter ? [ ] }:
    let
      stateDir = "/var/lib/${stateName}";
      runtimeDir = "/run/${stateName}";
      # On disk so a reboot inside the token's lifetime doesn't log in again.
      tokenFile = "${stateDir}/token";
    in
    {
      systemd.services.${serviceName} = {
        description = "Generate PIA WireGuard config";
        before = [ "${namespace}.service" ];
        wantedBy = [ "${namespace}.service" ];
        after = [ "network-online.target" ] ++ startAfter;
        wants = [ "network-online.target" ];
        path = with pkgs; [ bash curl jq gawk wireguard-tools iproute2 util-linux procps ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          StateDirectory = stateName;
          StateDirectoryMode = "0750";
          RuntimeDirectory = stateName;
          RuntimeDirectoryPreserve = true;
          WorkingDirectory = stateDir;
          TimeoutStartSec = "5min";
          Restart = "on-failure";
          # Back off so a PIA API outage doesn't turn into a login flood and an account throttle.
          RestartSec = "30s";
          RestartSteps = 6;
          RestartMaxDelaySec = "30min";
          LoadCredential = [ "pia_creds:${cfg.credentialsFile}" ];
          # The namespace Requires= this unit, so a failed attempt fails its start job too. That
          # leaves it inactive, not failed, and nothing else would start it once a retry
          # succeeds. Only after a failure: a plain restart must
          # not bring back a namespace that was stopped on purpose. Confined units a region switch
          # took down record themselves in pending-units.
          ExecStopPost = toString (pkgs.writeShellScript "${serviceName}-stop-post" ''
            if [ "$SERVICE_RESULT" != success ]; then touch ${runtimeDir}/recovering; fi
          '');
          ExecStartPost = toString (pkgs.writeShellScript "${serviceName}-post" ''
            if [ -e ${runtimeDir}/recovering ]; then
              rm -f ${runtimeDir}/recovering
              if ! ${pkgs.systemd}/bin/systemctl --quiet is-active ${namespace}.service; then
                ${pkgs.systemd}/bin/systemctl --no-block start ${namespace}.service
              fi
            fi
            if [ -s ${runtimeDir}/pending-units ]; then
              ${pkgs.systemd}/bin/systemctl --no-block start $(cat ${runtimeDir}/pending-units) || true
              rm -f ${runtimeDir}/pending-units
            fi
          '');
        };
        unitConfig = {
          StartLimitIntervalSec = "10min";
          StartLimitBurst = 20;
        };
        script = ''
          set -euo pipefail

          # get_region.sh fetches the server list once, without retrying.
          curl -sfL --max-time 5 --retry 60 --retry-delay 5 \
            --retry-connrefused --retry-all-errors \
            https://www.privateinternetaccess.com/ >/dev/null

          # Each tunnel needs its own token: PIA keeps one WireGuard peer per token per server.
          # Tokens last 24h; reusing one under 20h old keeps restarts and rebuilds from
          # logging in again, which gets the account throttled.
          if ! { [ -s ${tokenFile} ] && [ -n "$(find ${tokenFile} -mmin -1200)" ]; }; then
            user=$(sed -n '1p' "$CREDENTIALS_DIRECTORY/pia_creds")
            pass=$(sed -n '2p' "$CREDENTIALS_DIRECTORY/pia_creds")
            if [ -z "$user" ] || [ -z "$pass" ]; then
              echo "ERROR: credentialsFile must have username on line 1, password on line 2" >&2
              exit 1
            fi

            # A curl config on stdin keeps the credentials out of argv.
            quote() { printf '%s' "$1" | sed 's/[\\"]/\\&/g'; }
            response=$(printf 'form-string = "username=%s"\nform-string = "password=%s"\n' \
                "$(quote "$user")" "$(quote "$pass")" \
              | curl -s --max-time 30 -K - https://www.privateinternetaccess.com/api/client/v2/token)
            token=$(jq -r '.token // empty' <<<"$response" 2>/dev/null || true)
            if [ -z "$token" ]; then
              echo "ERROR: PIA login failed: $(head -c 120 <<<"$response" | tr -s '\n\r\t ' ' ')" >&2
              exit 1
            fi
            (umask 077; printf '%s\n' "$token" > ${tokenFile}.new)
            mv ${tokenFile}.new ${tokenFile}
            echo "Logged in to PIA; new token cached."
          fi
          PIA_TOKEN=$(cat ${tokenFile})
          export PIA_TOKEN

          # manual-connections uses relative paths and a hardcoded /opt/piavpn-manual state dir.
          work=$(mktemp -d)
          trap 'rm -rf "$work"' EXIT
          cp -rT ${piaSrc} "$work"
          chmod -R u+w "$work"
          mkdir -p "$work/state"
          grep -rIlZ --include='*.sh' /opt/piavpn-manual "$work" \
            | xargs -0 -r sed -i "s|/opt/piavpn-manual|$work/state|g"
          sed -i "s|^export wireguard_json\$|&\nprintf '%s' \"\$wireguard_json\" > $work/state/addkey.json|" \
            "$work/connect_to_wireguard_with_token.sh"
          grep -q addkey.json "$work/connect_to_wireguard_with_token.sh"
          cd "$work"

          region=${lib.escapeShellArg (if settings.region == null then "" else settings.region)}
          ${lib.optionalString (regionFile != null) ''
            # Read at runtime so pia-region can change it. Empty means lowest-latency auto-select.
            if [ -s ${regionFile} ]; then
              region=$(cat ${regionFile})
            fi
          ''}

          # get_region.sh, unlike run_setup.sh, reuses PIA_TOKEN instead of logging in again.
          # Empty PREFERRED_REGION means lowest-latency auto-select. Only generate a config here;
          # IPv6 isolation belongs to the VPN namespace.
          PREFERRED_REGION="$region" \
          PIA_CONNECT=false \
          PIA_PF=false \
          PIA_DNS=true \
          VPN_PROTOCOL=wireguard \
          MAX_LATENCY=${settings.maxLatency} \
          PIA_CONF_PATH="$work/pia.conf" \
            ./get_region.sh 2>&1 | sed -E 's/[0-9a-f]{64,}/<token redacted>/g'

          # get_region.sh exits 0 even when adding the key fails, which would leave the
          # previous config in place. Drop the cached token only when the server rejected it; a
          # busy server or a network problem leaves it good, and dropping it means a new login.
          if [ ! -s "$work/pia.conf" ]; then
            status=$(jq -r '.status // empty' "$work/state/addkey.json" 2>/dev/null || true)
            message=$(jq -r '.message // empty' "$work/state/addkey.json" 2>/dev/null || true)
            if [ -n "$status" ] && [ "$status" != OK ] && grep -qiE 'login|token|auth' <<<"$message"; then
              rm -f ${tokenFile}
              echo "ERROR: PIA rejected the token ($message); the next attempt logs in again" >&2
            else
              echo "ERROR: no WireGuard config was generated''${status:+ ($status: $message)}" >&2
            fi
            exit 1
          fi
          install -D -m 600 "$work/pia.conf" ${confPath}

          # World-readable so `pia-region` can report state without root.
          printf '%s\n' "''${region:-auto}" > ${runtimeDir}/region
          sed -n 's/^Endpoint *= *\([^:]*\).*/\1/p' ${confPath} > ${runtimeDir}/endpoint
        '';
      };

      systemd.timers.${serviceName} = lib.mkIf (settings.refreshTimer != null) {
        description = "Refresh PIA WireGuard config";
        wantedBy = [ "timers.target" ];
        # Not Persistent: a catch-up run at boot would race the boot-time login.
        timerConfig = {
          OnCalendar = settings.refreshTimer;
          RandomizedDelaySec = "1h";
          # Starting the already-active RemainAfterExit generator would be a no-op.
          Unit = "pia-refresh-${namespace}.service";
        };
      };

      systemd.services."pia-refresh-${namespace}" = lib.mkIf (settings.refreshTimer != null) {
        description = "Refresh the ${namespace} PIA tunnel";
        serviceConfig.Type = "oneshot";
        # Restarting the generator only try-restarts the namespace, which leaves a failed one
        # down; the start afterwards covers that without a second restart.
        path = [ pkgs.systemd pkgs.coreutils pkgs.gnugrep ];
        script = ''
          set -eu
          if [ "$(systemctl show -P ActiveState ${serviceName}.service)" = activating ]; then
            echo "${serviceName} is still starting; skipping this refresh"
            exit 0
          fi
          # Stopped on purpose stays stopped; a failed one is refreshed, which is how it recovers.
          if [ "$(systemctl is-active ${namespace}.service || true)" = inactive ]; then
            echo "${namespace} is stopped; skipping this refresh"
            exit 0
          fi
          # A tunnel in use is alive and doesn't need refreshing; restarting it would cut off
          # whatever is using it.
          for unit in ${lib.escapeShellArgs restartUnits}; do
            if systemctl is-active --quiet "$unit"; then
              echo "$unit is using ${namespace}; skipping this refresh"
              exit 0
            fi
          done
          ${lib.optionalString (inUseCheck != null) ''
            if ${inUseCheck}; then
              echo "${namespace} is in use; skipping this refresh"
              exit 0
            fi
          ''}
          # Starting the namespace after a failed restart would pull the generator in again at
          # once, skipping its back-off; its own retry starts the namespace when it succeeds.
          systemctl restart ${serviceName}.service
          systemctl start ${namespace}.service
        '';
      };

      # Fail-closed: namespace won't come up if conf gen fails.
      systemd.services.${namespace} = {
        requires = [ "${serviceName}.service" ];
        after = [ "${serviceName}.service" ];
        # A clean stop means it was wanted down; a recovering generator must not restart it.
        # A list, so it merges with VPN-Confinement's own ExecStopPost.
        serviceConfig.ExecStopPost = [
          (toString (pkgs.writeShellScript "${namespace}-stop-post" ''
            if [ "$SERVICE_RESULT" = success ]; then rm -f ${runtimeDir}/recovering; fi
          ''))
        ];
      };

      vpnNamespaces.${namespace} = {
        enable = true;
        wireguardConfigFile = confPath;
      };
    };

  confinedUnits =
    lib.optional cfg.confinedApps.qbittorrent.enable "qbittorrent.service"
    ++ lib.optional cfg.confinedApps.helium.enable "helium-vpn.service";
in
{
  options.services.pia-confinement = {
    enable = lib.mkEnableOption "PIA WireGuard tunnel confined to a network namespace";

    namespace = lib.mkOption {
      type = lib.types.str;
      default = "pia";
      description = "Name of the network namespace that vpn-confinement creates.";
    };

    region = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "us_east";
      description = ''
        PIA region code passed to manual-connections as PREFERRED_REGION.
        Set to null to let manual-connections pick the lowest-latency region
        below `maxLatency` automatically.

        This is only the boot default: `pia-region` writes ${regionFile} at
        runtime and that wins until cleared with `pia-region auto`.
      '';
    };

    maxLatency = lib.mkOption {
      type = lib.types.str;
      default = "0.05";
      example = "0.2";
      description = ''
        Max acceptable latency in seconds when auto-selecting a region
        (region = null). Ignored when region is set explicitly. PIA's default
        is 50 ms; raise this if auto-selection fails on a slow connection.
      '';
    };

    credentialsFile = lib.mkOption {
      type = lib.types.str;
      example = "/run/pia-creds/creds";
      description = ''
        Path to a file containing PIA credentials. Two lines:
          Line 1: PIA username (e.g. p1234567)
          Line 2: PIA password

        Read by every pia-wg-gen unit via systemd LoadCredential. The path can be
        created at runtime by another systemd unit (use Requires=/After= on the
        pia-wg-gen units); it does not need to exist at evaluation time.
      '';
    };

    confPath = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/pia/pia.conf";
      description = "Where the generated wg-quick conf is written, and what vpn-confinement consumes.";
    };

    refreshTimer = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "weekly";
      example = "monthly";
      description = "systemd OnCalendar value for the refresh timer. Set null to disable.";
    };

    tunnels = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          region = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "uk";
            description = "PIA region code, or null to select the lowest-latency region below maxLatency.";
          };

          maxLatency = lib.mkOption {
            type = lib.types.str;
            default = "0.05";
            example = "0.2";
            description = "Maximum latency in seconds when region is null.";
          };

          refreshTimer = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = "weekly";
            example = "monthly";
            description = "systemd OnCalendar value for the refresh timer. Set null to disable.";
          };

          inUseCheck = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "virsh domstate my-vm | grep -qx running";
            description = "Shell command that succeeds while something uses the tunnel; the refresh is skipped then.";
          };
        };
      });
      default = { };
      description = "Independent PIA tunnels keyed by namespace name (1–7 letters, digits, underscores or hyphens, starting with a letter or digit).";
    };

    confinedApps.qbittorrent = {
      enable = lib.mkEnableOption "qbittorrent system service confined to the PIA namespace";

      user = lib.mkOption {
        type = lib.types.str;
        description = "User to run qbittorrent as. Must have a working desktop session.";
      };

      uid = lib.mkOption {
        type = lib.types.int;
        default = 1000;
        description = "UID of the user above (for XDG_RUNTIME_DIR / DBus path).";
      };

      waylandDisplay = lib.mkOption {
        type = lib.types.str;
        default = "wayland-1";
        description = "Name of the user session's wayland socket (check `ls /run/user/<uid>/`).";
      };
    };

    confinedApps.helium = {
      enable = lib.mkEnableOption "a second Helium instance, confined to the PIA namespace";

      user = lib.mkOption {
        type = lib.types.str;
        description = "User to run Helium as. Must have a working desktop session.";
      };

      uid = lib.mkOption {
        type = lib.types.int;
        default = 1000;
        description = "UID of the user above (for XDG_RUNTIME_DIR / DBus path).";
      };

      waylandDisplay = lib.mkOption {
        type = lib.types.str;
        default = "wayland-1";
        description = "Name of the user session's wayland socket (check `ls /run/user/<uid>/`).";
      };

      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.helium;
        defaultText = "pkgs.helium";
        description = "Helium package to run. Should match the unconfined instance's package.";
      };

      profileDir = lib.mkOption {
        type = lib.types.str;
        default = ".config/net.imput.helium-vpn";
        description = ''
          Profile directory, relative to the user's home. MUST differ from the unconfined
          instance's profile: Chromium hands a launch off to whichever process already holds
          that profile's singleton socket, so a shared profile would silently route the
          confined launch into the unconfined browser.
        '';
      };
    };

    regionSwitcher = {
      enable = lib.mkEnableOption "the `pia-region` CLI for changing region without a rebuild";

      user = lib.mkOption {
        type = lib.types.str;
        description = "User allowed to drive the switch (via polkit, no password).";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      assertions = lib.mapAttrsToList (name: _: {
        assertion =
          builtins.match "[a-zA-Z0-9][a-zA-Z0-9_-]{0,6}" name != null
          && name != ns;
        message = "PIA tunnel '${name}' must have a valid 1–7 character namespace name that differs from the primary namespace '${ns}'.";
      }) cfg.tunnels;

    }

    (mkTunnel {
      namespace = ns;
      serviceName = "pia-wg-gen";
      stateName = "pia";
      confPath = cfg.confPath;
      settings = cfg;
      restartUnits = confinedUnits;
      inherit regionFile;
    })

    (let
      names = builtins.attrNames cfg.tunnels;
      # One at a time, after the primary: simultaneous boot-time logins get the account throttled.
      tunnels = lib.imap0 (i: name: mkTunnel {
        namespace = name;
        serviceName = "pia-wg-gen-${name}";
        stateName = "pia-${name}";
        confPath = "/var/lib/pia-${name}/pia.conf";
        settings = cfg.tunnels.${name};
        inherit (cfg.tunnels.${name}) inUseCheck;
        startAfter = [ (if i == 0 then "pia-wg-gen.service" else "pia-wg-gen-${builtins.elemAt names (i - 1)}.service") ];
      }) names;
    in {
      systemd.services = lib.mkMerge (map (tunnel: tunnel.systemd.services) tunnels);
      systemd.timers = lib.mkMerge (map (tunnel: tunnel.systemd.timers) tunnels);
      vpnNamespaces = lib.mkMerge (map (tunnel: tunnel.vpnNamespaces) tunnels);
    })

    (lib.mkIf cfg.confinedApps.qbittorrent.enable (
      let
        qbt = cfg.confinedApps.qbittorrent;

        launcher = pkgs.writeShellScriptBin "qbittorrent" ''
          set -eu
          if ! ${pkgs.systemd}/bin/systemctl is-active --quiet qbittorrent.service; then
            ${pkgs.systemd}/bin/systemctl start qbittorrent.service
            sleep 2
          fi
          [ "$#" -eq 0 ] && exit 0
          exec ${pkgs.qbittorrent}/bin/qbittorrent "$@"
        '';

        qbittorrent-vpn = pkgs.symlinkJoin {
          name = "qbittorrent-vpn";
          paths = [ pkgs.qbittorrent ];
          postBuild = ''
            rm $out/bin/qbittorrent
            ln -s ${launcher}/bin/qbittorrent $out/bin/qbittorrent
          '';
        };
      in
      {
        environment.systemPackages = [ qbittorrent-vpn ];

        systemd.services.qbittorrent = {
          description = "qBittorrent (confined to ${ns} netns)";
          vpnConfinement = {
            enable = true;
            vpnNamespace = ns;
          };
          serviceConfig = {
            Type = "simple";
            User = qbt.user;
            Group = "users";
            Restart = "on-failure";
            RestartSec = "5s";
            ExecStart = "${pkgs.qbittorrent}/bin/qbittorrent";
          };
          environment = sessionEnv qbt // {
            QT_QPA_PLATFORM = "wayland;xcb";
          };
        };

        security.polkit.extraConfig = manageUnitRule qbt.user ''unit == "qbittorrent.service"'';
      }
    ))

    (lib.mkIf cfg.confinedApps.helium.enable (
      let
        hlm = cfg.confinedApps.helium;
        profile = "/home/${hlm.user}/${hlm.profileDir}";
        socket = "${profile}/SingletonSocket";
        handoff = ''${hlm.package}/bin/helium --user-data-dir=${profile}'';

        launcher = pkgs.writeShellScriptBin "helium-vpn" ''
          set -eu

          # Without the socket, the exec below would open the profile here, unconfined.
          if [ ! -S ${socket} ]; then
            ${pkgs.systemd}/bin/systemctl start helium-vpn.service
            for _ in $(${pkgs.coreutils}/bin/seq 100); do
              [ -S ${socket} ] && break
              ${pkgs.coreutils}/bin/sleep 0.1
            done
            if [ ! -S ${socket} ]; then
              echo "helium-vpn.service did not come up; is the ${ns} namespace running?" >&2
              exit 1
            fi
            if [ "$#" -eq 0 ]; then exit 0; fi
          fi

          exec ${handoff} "$@"
        '';

        desktopItem = pkgs.makeDesktopItem {
          name = "helium-vpn";
          desktopName = "Helium (VPN)";
          genericName = "Web Browser";
          exec = "${launcher}/bin/helium-vpn %U";
          icon = "${hlm.package}/share/icons/hicolor/256x256/apps/helium.png";
          categories = [ "Network" "WebBrowser" ];
          startupWMClass = "helium-vpn";
          # No mimeTypes: this must never win the default http/https handler.
        };
      in
      {
        environment.systemPackages = [ launcher desktopItem ];

        systemd.services.helium-vpn = {
          description = "Helium (confined to ${ns} netns)";
          vpnConfinement = {
            enable = true;
            vpnNamespace = ns;
          };
          serviceConfig = {
            Type = "simple";
            User = hlm.user;
            Group = "users";
            Restart = "no";
            ExecStart = "${handoff} --class=helium-vpn";
          };
          environment = sessionEnv hlm // {
            NIXOS_OZONE_WL = "1";
          };
        };

        security.polkit.extraConfig = manageUnitRule hlm.user ''unit == "helium-vpn.service"'';
      }
    ))

    (lib.mkIf cfg.regionSwitcher.enable (
      let
        serverList = "https://serverlist.piaservers.net/vpninfo/servers/v6";

        cli = pkgs.writeShellScriptBin "pia-region" ''
          set -eu
          PATH=${lib.makeBinPath (with pkgs; [ coreutils curl jq gawk systemd ])}

          # The serverlist is JSON on line 1 followed by a detached signature.
          regions() { curl -sf --max-time 15 ${serverList} | head -1; }

          status() {
            printf 'region:   %s\n' "$(cat ${runtimeDir}/region 2>/dev/null || echo 'unknown (pia-wg-gen has not run)')"
            endpoint=$(cat ${runtimeDir}/endpoint 2>/dev/null || true)
            if [ -n "$endpoint" ]; then
              name=$(regions | jq -r --arg ip "$endpoint" \
                '.regions[] | select(any(.servers.wg[]?; .ip == $ip)) | .name' | head -1)
              printf 'endpoint: %s%s\n' "$endpoint" "''${name:+  ($name)}"
            fi
          }

          switch() {
            target=$1
            if [ "$target" != auto ]; then
              # Validate before tearing anything down; also keeps the instance name sane.
              case "$target" in
                *[!a-z0-9_-]*) echo "pia-region: invalid region id '$target'" >&2; exit 1 ;;
              esac
              if ! regions | jq -e --arg id "$target" 'any(.regions[]; .id == $id)' >/dev/null; then
                echo "pia-region: no such region '$target' — see 'pia-region list'" >&2
                exit 1
              fi
            fi

            echo "pia-region: switching to $target (this takes a moment)..." >&2
            if ! systemctl start "pia-region@$target.service"; then
              echo "pia-region: switch failed — journalctl -u pia-region@$target.service" >&2
              exit 1
            fi
            status
          }

          case "''${1-}" in
            "" | status) status ;;
            list)
              regions | jq -r '.regions[] | "\(.id)|\(.name)|\(if .port_forward then "PF" else "" end)"' \
                | sort | awk -F'|' '{ printf "%-28s %-4s %s\n", $1, $3, $2 }'
              ;;
            -h | --help)
              echo "usage: pia-region [status | list | auto | <region-id>]"
              ;;
            *) switch "$1" ;;
          esac
        '';
      in
      {
        environment.systemPackages = [ cli ];

        systemd.services."pia-region@" = {
          description = "Switch the PIA tunnel to region %i";
          path = with pkgs; [ coreutils systemd ];
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "pia";
            StateDirectoryMode = "0750";
            TimeoutStartSec = "6min";
          };
          # Via scriptArgs, not the script body: systemd expands %i in unit directives only,
          # and NixOS puts `script` in a store file where it would stay literal.
          scriptArgs = "%i";
          script = ''
            set -euo pipefail
            region=$1
            case "$region" in
              *[!a-z0-9_-]*) echo "invalid region id" >&2; exit 1 ;;
            esac

            if [ "$region" = auto ]; then
              rm -f ${regionFile}
            else
              printf '%s\n' "$region" > ${regionFile}
            fi

            # Restarting ${ns} kills anything bound to it.
            running=""
            for unit in ${lib.escapeShellArgs confinedUnits}; do
              if systemctl is-active --quiet "$unit"; then running="$running $unit"; fi
            done

            # pia-wg-gen starts these once it succeeds, even if that is a later retry.
            rm -f ${runtimeDir}/pending-units
            if [ -n "$running" ]; then printf '%s\n' $running > ${runtimeDir}/pending-units; fi

            # pia.service Requires= won't re-run a RemainAfterExit oneshot that is already
            # active, so restart the generator. That only try-restarts ${ns}; start it in case it
            # had failed. Not after a failed restart: the start would pull the generator in again
            # at once, skipping its back-off, and its own retry starts ${ns} when it succeeds.
            systemctl restart pia-wg-gen.service
            systemctl start ${ns}.service
          '';
        };

        security.polkit.extraConfig =
          manageUnitRule cfg.regionSwitcher.user ''unit.indexOf("pia-region@") == 0'';
      }
    ))
  ]);
}
