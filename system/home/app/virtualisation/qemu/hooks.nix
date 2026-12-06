{ lib, pkgs, ... }:

let
  pinning = import ../libvirt/lib/pinning.nix;
  hostCores = pinning.hostCores;
  allCores = pinning.allCores;
in
{
  systemd.services."libvirt-nosleep@" = {
    script = ''
      systemd-inhibit --what=sleep --why="Libvirt domain \"%i\" is running" --who=%U --mode=block sleep infinity
    '';
  };
  virtualisation.libvirtd.hooks.qemu = {
    "cpu-isolate" = lib.getExe (
      pkgs.writeShellApplication {
        name = "qemu-hook";

        runtimeInputs = [
          pkgs.systemd
        ];

        text = ''
          #!/bin/sh

          object=$1
          command=$2

          case "$object" in
            win11-base|win11-rblx|win11-rblx-2|gaming|osx-kvm-gpu) pinned=1 ;;
            *) pinned=0 ;;
          esac

          if [ "$command" = "prepare" ]; then
            systemctl start libvirt-nosleep@"$object"
          elif [ "$command" = "started" ] && [ "$pinned" = 1 ]; then
            systemctl set-property --runtime -- system.slice AllowedCPUs=${hostCores}
            systemctl set-property --runtime -- user.slice AllowedCPUs=${hostCores}
            systemctl set-property --runtime -- init.scope AllowedCPUs=${hostCores}
          elif [ "$command" = "release" ]; then
            systemctl stop libvirt-nosleep@"$object"
            if [ "$pinned" = 1 ]; then
              systemctl set-property --runtime -- system.slice AllowedCPUs=${allCores}
              systemctl set-property --runtime -- user.slice AllowedCPUs=${allCores}
              systemctl set-property --runtime -- init.scope AllowedCPUs=${allCores}
            fi
          fi
        '';
      }
    );

    # On-demand 2MB hugepages can't allocate on a fragmented host.
    "hugepage-defrag" = lib.getExe (
      pkgs.writeShellApplication {
        name = "qemu-hugepage-defrag";

        runtimeInputs = [
          pkgs.coreutils
        ];

        text = ''
          #!/bin/sh

          command=$2

          if [ "$command" = "prepare" ]; then
            sync
            echo 3 > /proc/sys/vm/drop_caches || true
            echo 1 > /proc/sys/vm/compact_memory || true
          fi
        '';
      }
    );
  };
}
