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
}
