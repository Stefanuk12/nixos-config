{ config, lib, pkgs, ... }:

let
  profile = "${config.xdg.configHome}/crossmacro/profiles/default";
  hotkeys = pkgs.writeText "hotkeys.json" (builtins.toJSON {
    recordingHotkey = "Shift+F8";
    playbackHotkey = "Shift+F9";
    pauseHotkey = "Shift+F10";
  });
in
{
  # Keep plain F8–F10 free without overwriting subsequent GUI edits.
  home.activation.crossmacro = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${profile}" ]; then
      run install -Dm600 ${hotkeys} "${profile}/hotkeys.json"
    fi
  '';

  wayland.windowManager.hyprland.extraConfig = ''
    hl.on("hyprland.start", function()
      hl.exec_cmd("${lib.getExe pkgs.crossmacro} --start-minimized")
    end)
  '';
}
