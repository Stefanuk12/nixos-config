{ lib, pkgs, ... }:

{
  xdg.desktopEntries.noxira = {
    name = "Noxira";
    exec = "noxira-sandbox app";
    icon = "input-gaming";
    terminal = false;
    categories = [ "Game" ];
    settings.StartupWMClass = "noxira";
  };

  # Exposes a security-context-restricted Wayland socket at $XDG_RUNTIME_DIR/wayland-2 that the
  # sandbox (noxira-sandbox.nix) binds in place of the real wayland-1. Hyprland then withholds the
  # privileged protocols (screencopy, data-control, virtual keyboard/pointer) from the executor, so
  # it cannot capture the screen, read the clipboard, or inject input into windows outside the jail.
  # The socket is named wayland-2 (a plausible second compositor socket) rather than after the
  # executor, so its source path does not name it in the engine's mountinfo. Must stay running: the
  # context lives only as long as way-secure does.
  systemd.user.services.noxira-wayland-secure = {
    Unit = {
      Description = "Security-context Wayland socket for the Noxira sandbox";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
    Service = {
      Environment = "WAYLAND_DISPLAY=wayland-1";
      ExecStartPre = "${pkgs.coreutils}/bin/rm -f %t/wayland-2";
      ExecStart = "${lib.getExe pkgs.way-secure} --socket-path %t/wayland-2 --sandbox-engine noxira";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };

  # Scrubs monitor identity from wl_output (see the wl-output-scrub crate), chaining in front of
  # the security-context socket: engine -> this wayland-1 -> way-secure's wayland-2 -> Hyprland's
  # wayland-1. A dedicated runtime dir gives the acceptor a known name (wayland-1); the upstream
  # path is absolute so XDG_RUNTIME_DIR only names the listen socket.
  systemd.user.services.noxira-wayland-scrub = {
    Unit = {
      Description = "wl_output monitor-identity scrubbing proxy for the Noxira sandbox";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" "noxira-wayland-secure.service" ];
      Requires = [ "noxira-wayland-secure.service" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
    Service = {
      RuntimeDirectory = "wl";
      Environment = [
        "WAYLAND_DISPLAY=%t/wayland-2"
        "XDG_RUNTIME_DIR=%t/wl"
      ];
      ExecStart = "${lib.getExe pkgs.wl-output-scrub}";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
