{ pkgs, lib, ... }:

let
  gap = 16;
  tileW = 480;
  tileH = 270;
  # Tiles are never focused, so the inactive value is the one that applies.
  opacity = "0.75 0.75";
  stash = "special:camstash";

  # Popouts start titled "Discord Popout" before being renamed to the speaker.
  match = { class = "^vesktop$"; initial_title = "^Discord Popout$"; };

  overlay = pkgs.writeShellApplication {
    name = "discord-camera-overlay";
    runtimeInputs = [
      pkgs.jq
      pkgs.libnotify
    ];
    text = ''
      # toggle (keybind) | arrange (watcher: keeps current shown/stashed state) | stash
      mode=''${1:-toggle}

      clients=$(hyprctl clients -j)
      # Deliberately broader than the window rule's match, in case Discord retitles popouts.
      filter='.[] | select(.class == "vesktop" and .initialTitle != "Discord")'

      mapfile -t popouts < <(jq -r "$filter | .address" <<<"$clients")

      if [ ''${#popouts[@]} -eq 0 ]; then
        if [ "$mode" = toggle ]; then
          notify-send -a "Camera overlay" "No camera popouts open" \
            "Join a call with cameras on, or pop a tile out by hand."
        fi
        exit 0
      fi

      pinned=$(jq "[$filter | select(.pinned)] | length" <<<"$clients")
      hidden=$(jq "[$filter | select(.workspace.name == \"${stash}\")] | length" <<<"$clients")

      case "$mode" in
        stash) hide=1 ;;
        toggle) [ "$pinned" -gt 0 ] && hide=1 || hide=0 ;;
        *) [ "$hidden" -gt 0 ] && hide=1 || hide=0 ;;
      esac

      # A window left pinned ignores a silent workspace move and stays on screen, so unpin first.
      if [ "$hide" = 1 ]; then
        for a in "''${popouts[@]}"; do
          sel="window = \"address:$a\""
          hyprctl eval "
            hl.dispatch(hl.dsp.window.set_prop({ prop = \"no_screen_share\", value = \"true\", $sel }))
            hl.dispatch(hl.dsp.window.pin({ action = \"disable\", $sel }))
            hl.dispatch(hl.dsp.window.move({ workspace = \"${stash}\", follow = false, $sel }))" >/dev/null
        done
        exit 0
      fi

      mon=$(hyprctl monitors -j | jq -r 'first(.[] | select(.focused)) | .id')

      # Subtract reserved space so tiles stay clear of the bar outside real fullscreen.
      read -r mx my mw mh ws < <(hyprctl monitors -j | jq -r --argjson id "$mon" '
        first(.[] | select(.id == $id))
        | "\(.x + .reserved[0]) \(.y + .reserved[1])"
        + " \((.width / .scale | floor) - .reserved[0] - .reserved[2])"
        + " \((.height / .scale | floor) - .reserved[1] - .reserved[3]) \(.activeWorkspace.id)"')

      n=''${#popouts[@]}
      if [ "$n" -le 4 ]; then
        w=${toString tileW}
        h=${toString tileH}
      else
        # Past four corners the tiles become a column down the right edge, shrunk to fit.
        h=$(( (mh - ${toString gap} * (n + 1)) / n ))
        w=$(( h * 16 / 9 ))
      fi

      i=0
      for a in "''${popouts[@]}"; do
        if [ "$n" -le 4 ]; then
          case $i in
            0) x=$(( mx + mw - ${toString gap} - w )); y=$(( my + ${toString gap} )) ;;
            1) x=$(( mx + mw - ${toString gap} - w )); y=$(( my + mh - ${toString gap} - h )) ;;
            2) x=$(( mx + ${toString gap} ));         y=$(( my + mh - ${toString gap} - h )) ;;
            *) x=$(( mx + ${toString gap} ));         y=$(( my + ${toString gap} )) ;;
          esac
        else
          x=$(( mx + mw - ${toString gap} - w ))
          y=$(( my + ${toString gap} + i * (h + ${toString gap}) ))
        fi

        sel="window = \"address:$a\""
        hyprctl eval "
          hl.dispatch(hl.dsp.window.move({ workspace = $ws, follow = false, $sel }))
          hl.dispatch(hl.dsp.window.set_prop({ prop = \"no_screen_share\", value = \"true\", $sel }))
          hl.dispatch(hl.dsp.window.float({ action = \"enable\", $sel }))
          hl.dispatch(hl.dsp.window.resize({ x = $w, y = $h, $sel }))
          hl.dispatch(hl.dsp.window.move({ x = $x, y = $y, $sel }))
          hl.dispatch(hl.dsp.window.pin({ action = \"enable\", $sel }))" >/dev/null
        i=$(( i + 1 ))
      done
    '';
  };

  # Popouts open in a burst, so debounce Hyprland window events.
  watcher = pkgs.writeShellApplication {
    name = "discord-camera-overlay-watch";
    runtimeInputs = [ pkgs.socat ];
    bashOptions = [
      "nounset"
      "pipefail"
    ];
    text = ''
      sock="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock"

      pending=""
      socat -U - "UNIX-CONNECT:$sock" | while read -r line; do
        case "$line" in
          openwindow\>\>*vesktop,*|closewindow\>\>*) ;;
          *) continue ;;
        esac

        [ -n "$pending" ] && kill "$pending" 2>/dev/null
        ( sleep 0.7; ${lib.getExe overlay} arrange ) &
        pending=$!
      done
    '';
  };
in
{
  wayland.windowManager.hyprland.settings = {
    window_rule = [
      {
        inherit match opacity;
        float = true;
        size = "${toString tileW} ${toString tileH}";
        keep_aspect_ratio = true;
        no_initial_focus = true;
        # Hides from portal capture only; Sunshine (KMS) still shows them.
        no_screen_share = true;
        # No pin here: the script reads pinned state to decide stash vs. arrange.
      }
    ];

    bind = [
      {
        _args = [
          "SUPER + ALT + D"
          (lib.generators.mkLuaInline "hl.dsp.exec_cmd(\"${lib.getExe overlay}\")")
          { description = "Toggle Discord camera overlay"; }
        ];
      }
    ];
  };

  systemd.user.services.discord-camera-overlay = {
    Unit = {
      Description = "Arrange Discord camera popouts into the screen corners as they open";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = lib.getExe watcher;
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
