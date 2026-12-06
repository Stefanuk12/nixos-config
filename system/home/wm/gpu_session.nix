{ pkgs, ... }:

let
  hw = import ../../../hosts/home/hardware-profile.nix;

  mkGpuScript =
    name:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = with pkgs; [ pciutils libvirt kmod psmisc gawk gnugrep gnused ];
      # The scripts call sudo themselves; run as root that is a no-op.
      text = ''exec sh ${../app/virtualisation/scripts + "/${name}.sh"} "$@"'';
    };

  dgpuEnable = mkGpuScript "dgpu-enable";
  dgpuDisable = mkGpuScript "dgpu-disable";

  # The G95NC is on HDMI (iGPU) and DP (5080) and answers DDC on HDMI even while showing DP, so
  # that bus is tried first (~0.3s); `ddcutil detect` (~7s) is the fallback.
  monitorInput = pkgs.writeShellApplication {
    name = "g95nc-input";
    runtimeInputs = with pkgs; [ ddcutil gawk coreutils ];
    text = ''
      case "''${1:-}" in
        dp) code=0x0f ;;
        hdmi) code=0x11 ;;
        *) echo "usage: g95nc-input dp|hdmi" >&2; exit 2 ;;
      esac
      for ddc in /sys/bus/pci/devices/${hw.igpu.pciAddr}/drm/card*/card*-HDMI-A-1/ddc; do
        [ -e "$ddc" ] || continue
        bus=$(basename "$(readlink -f "$ddc")")
        ddcutil --noverify --bus "''${bus#i2c-}" setvcp 60 "$code" 2>/dev/null && exit 0
      done
      for d in $(ddcutil detect --terse 2>/dev/null | awk '/^Display/ { n = $2 } /HNTL800011/ { print n }'); do
        ddcutil --noverify -d "$d" setvcp 60 "$code" 2>/dev/null && exit 0
      done
      echo "no G95NC answered DDC" >&2
      exit 1
    '';
  };

  # The mode file env-hyprland reads lives in XDG_RUNTIME_DIR, so a plain uwsm login never sees a
  # stale one.
  launcher = pkgs.writeShellApplication {
    name = "hyprland-gpu-session";
    runtimeInputs = with pkgs; [ coreutils systemd util-linux uwsm ];
    text = ''
      mode="$1"
      err="$XDG_RUNTIME_DIR/gpu-session-error"
      rm -f "$err"

      case "$mode" in
        attached)
          if [ ! -e /dev/dri/rtx5080 ]; then
            /run/wrappers/bin/sudo -n ${dgpuEnable}/bin/dgpu-enable 2>&1 | logger -t gpu-session \
              || echo "dgpu-enable failed; running on the iGPU" > "$err"
            udevadm settle --timeout=10 || true
          fi
          [ -e /dev/dri/rtx5080 ] || { mode=detached; [ -s "$err" ] || echo "5080 never appeared; running on the iGPU" > "$err"; }
          ;;
        detached)
          if [ -e /dev/dri/rtx5080 ]; then
            /run/wrappers/bin/sudo -n ${dgpuDisable}/bin/dgpu-disable 2>&1 | logger -t gpu-session \
              || echo "dgpu-disable failed (something holds the 5080); run it again once that's closed" > "$err"
          fi
          ;;
        *) echo "usage: hyprland-gpu-session attached|detached" >&2; exit 2 ;;
      esac

      echo "$mode" > "$XDG_RUNTIME_DIR/gpu-session-mode"

      # The greeter only shows on HDMI, so an attached session hands the monitor back on the way out.
      if [ "$mode" = attached ]; then
        ${monitorInput}/bin/g95nc-input dp 2>&1 | logger -t gpu-session &
      else
        ${monitorInput}/bin/g95nc-input hdmi 2>&1 | logger -t gpu-session &
      fi
      uwsm start -e -D Hyprland hyprland.desktop || rc=$?
      [ "$mode" = attached ] && { ${monitorInput}/bin/g95nc-input hdmi 2>&1 | logger -t gpu-session || true; }
      exit "''${rc:-0}"
    '';
  };

  mkSession = mode: label: ''
    [Desktop Entry]
    Name=Hyprland (dGPU ${label})
    Comment=Hyprland with the RTX 5080 ${label}
    Exec=${launcher}/bin/hyprland-gpu-session ${mode}
    TryExec=${launcher}/bin/hyprland-gpu-session
    DesktopNames=Hyprland
    Type=Application
  '';

  sessions = pkgs.runCommand "hyprland-gpu-sessions" {
    passthru.providedSessions = [ "hyprland-dgpu-attached" "hyprland-dgpu-detached" ];
  } ''
    mkdir -p $out/share/wayland-sessions
    cat > $out/share/wayland-sessions/hyprland-dgpu-attached.desktop <<'EOF'
    ${mkSession "attached" "attached"}
    EOF
    cat > $out/share/wayland-sessions/hyprland-dgpu-detached.desktop <<'EOF'
    ${mkSession "detached" "detached"}
    EOF
  '';
in
{
  services.displayManager.sessionPackages = [ sessions ];

  hardware.i2c.enable = true;
  users.users.stefan.extraGroups = [ "i2c" ];
  environment.systemPackages = [ monitorInput ];

  # The G95NC keeps its input across power cycles, and a reboot from an attached session kills the
  # launcher before it switches back, leaving the greeter behind DP.
  systemd.services.g95nc-hdmi-at-boot = {
    wantedBy = [ "greetd.service" ];
    after = [ "systemd-modules-load.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${monitorInput}/bin/g95nc-input hdmi";
    };
  };

  # The launcher runs before any compositor exists, so there is nowhere to type a password.
  security.sudo.extraRules = [
    {
      users = [ "stefan" ];
      commands = [
        { command = "${dgpuEnable}/bin/dgpu-enable"; options = [ "NOPASSWD" ]; }
        { command = "${dgpuDisable}/bin/dgpu-disable"; options = [ "NOPASSWD" ]; }
      ];
    }
  ];
}
