{ lib, pkgs, ... }:

{
  systemd.services."libvirt-nosleep@" = {
    script = ''
      systemd-inhibit --what=sleep --why="Libvirt domain \"%i\" is running" --who=%U --mode=block sleep infinity
    '';
  };
  virtualisation.libvirtd.hooks.qemu = {
    nosleep = lib.getExe (
      pkgs.writeShellApplication {
        name = "qemu-nosleep";

        runtimeInputs = [
          pkgs.systemd
        ];

        text = ''
          case "$2" in
            prepare) systemctl start libvirt-nosleep@"$1" ;;
            release) systemctl stop libvirt-nosleep@"$1" ;;
          esac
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
