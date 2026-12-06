{ pkgs, ... }:

let
  hw = import ../../../../hosts/home/hardware-profile.nix;

  # sunshine.conf's iGPU HDMI-A-1 doesn't exist in the "dGPU attached" session. Overrides go on
  # the command line so the web UI can still save the file.
  launcher = pkgs.writeShellScript "sunshine-gpu-session" ''
    if [ "$(cat "$XDG_RUNTIME_DIR/gpu-session-mode" 2>/dev/null)" = attached ]; then
      # The 5080's DP connector number changes between boots.
      card=$(basename "$(readlink -f /dev/dri/rtx5080)")
      output=DP-4
      for c in /sys/class/drm/"$card"-DP-*; do
        if [ "$(cat "$c/status")" = connected ]; then
          output=''${c##*/"$card"-}
          break
        fi
      done
      exec /run/wrappers/bin/sunshine output_name="$output" encoder=nvenc \
        adapter_name=/dev/dri/by-path/pci-${hw.dgpu.pciAddr}-render
    fi
    exec /run/wrappers/bin/sunshine
  '';
in
{
  xdg.configFile."systemd/user/sunshine.service.d/gpu-session.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${launcher}
  '';
}
