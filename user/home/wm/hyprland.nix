{ config, pkgs, lib, ... }:

let
  gpuEnv = import ../../../hosts/home/gpu-env.nix;

  # playerctl and Spotify give no on-screen feedback for the bare media keys.
  spotifyOsd = pkgs.writeShellApplication {
    name = "spotify-osd";
    runtimeInputs = with pkgs; [
      playerctl
      libnotify
      gawk
      coreutils
    ];
    text = ''
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/spotify-notify"
      mkdir -p "$cache"
      cover="$cache/cover.jpg"          # cached by the spotify-notify service
      statefile="$cache/premute-vol"
      idfile="$cache/notify-id"         # shared with spotify-notify so both update one popup

      # noctalia honours replaces_id but no stack-tag hint, so the id is remembered (-p prints, -r reuses).
      notify() {
        local icon=spotify
        [ -f "$cover" ] && icon="$cover"
        local args=(-a Spotify -t 1500 -i "$icon" -p)
        local last new
        last=$(cat "$idfile" 2>/dev/null || echo 0)
        case "$last" in "" | *[!0-9]*) last=0 ;; esac
        [ "$last" -gt 0 ] && args+=(-r "$last")
        [ -n "''${3:-}" ] && args+=(-h "int:value:$3")
        if new=$(notify-send "''${args[@]}" "$1" "$2"); then
          printf '%s' "$new" > "$idfile"
        fi
      }

      vol_pct() {
        local v
        v=$(playerctl -p spotify volume 2>/dev/null) || { echo 0; return; }
        awk -v v="$v" 'BEGIN { p = v*100; if (p<0) p=0; if (p>100) p=100; printf "%d", p+0.5 }'
      }

      # seconds -> M:SS
      fmt() {
        awk -v s="$1" 'BEGIN { s = int(s+0.5); if (s<0) s=0; printf "%d:%02d", int(s/60), s%60 }'
      }

      title=$(playerctl -p spotify,%any metadata title 2>/dev/null) || true
      artist=$(playerctl -p spotify,%any metadata artist 2>/dev/null) || true

      case "''${1:-}" in
        up | down)
          if [ "$1" = up ]; then
            playerctl -p spotify volume 0.05+
          else
            playerctl -p spotify volume 0.05-
          fi
          pct=$(vol_pct)
          notify "$title — $artist" "Volume $pct%" "$pct"
          ;;
        mute)
          vol=$(playerctl -p spotify volume 2>/dev/null) || exit 0
          if awk -v v="$vol" 'BEGIN { exit !(v > 0) }'; then
            printf '%s' "$vol" > "$statefile"
            playerctl -p spotify volume 0
            notify "$title — $artist" "Muted" 0
          else
            restore=$(cat "$statefile" 2>/dev/null || echo 0.5)
            playerctl -p spotify volume "$restore"
            pct=$(vol_pct)
            notify "$title — $artist" "Volume $pct%" "$pct"
          fi
          ;;
        playpause)
          if [ "$(playerctl -p spotify,%any status 2>/dev/null)" = Playing ]; then
            playerctl -p spotify,%any pause
            state=Paused
          else
            playerctl -p spotify,%any play
            state=Playing
          fi
          pos=$(playerctl -p spotify,%any position 2>/dev/null) || pos=0
          len=$(playerctl -p spotify,%any metadata mpris:length 2>/dev/null) || len=0
          len_s=$(awk -v l="$len" 'BEGIN { printf "%.3f", l/1000000 }')
          prog=$(awk -v p="$pos" -v l="$len" 'BEGIN { l=l/1000000; if (l<=0) { print 0; exit } r=p/l*100; if (r<0) r=0; if (r>100) r=100; printf "%d", r+0.5 }')
          notify "$title — $artist" "$state · $(fmt "$pos") / $(fmt "$len_s")" "$prog"
          ;;
      esac
    '';
  };

  # Guard: Helium needs the portal up, which otherwise only D-Bus-activates on first use.
  heliumDeferred = pkgs.writeShellApplication {
    name = "helium-deferred";
    runtimeInputs = with pkgs; [ glib helium systemd ];
    text = ''
      systemctl --user start xdg-desktop-portal.service || true
      gdbus wait --session --timeout 30 org.freedesktop.portal.Desktop || true
      exec helium "$@"
    '';
  };

  # Dwindle splits whatever is focused at map time, so parallel launches land in race order.
  # Sequential launches + preselect pin: Spotify over Beeper | Helium | VSCodium (right half).
  workspaceOneLayout = pkgs.writeShellApplication {
    name = "workspace-one-layout";
    runtimeInputs = with pkgs; [ hyprland jq coreutils ];
    text = ''
      tiled() {
        hyprctl -j clients | jq -r '.[] | select(.workspace.id == 1 and .mapped and (.floating | not)) | .address'
      }

      # Waits by address rather than class: Spotify maps before it sets its class.
      launch() {
        local before addr
        before=$(tiled)
        hyprctl dispatch "hl.dsp.exec_cmd(\"$1\", { workspace = \"1 silent\" })" >/dev/null
        for _ in $(seq 120); do
          addr=$(comm -13 <(sort <<<"$before") <(tiled | sort) | head -n1)
          if [ -n "$addr" ]; then
            echo "$addr"
            return
          fi
          sleep 0.25
        done
      }

      split() {
        [ -n "$1" ] || return 0
        hyprctl eval "hl.dispatch(hl.dsp.focus({ window = \"address:$1\" })) hl.dispatch(hl.dsp.layout(\"preselect $2\"))" >/dev/null
      }

      codium=$(launch codium)
      split "$codium" l
      helium=$(launch ${lib.getExe heliumDeferred})
      split "$helium" l
      spotify=$(launch spotify)
      split "$spotify" d
      launch beeper >/dev/null
    '';
  };

  terminal = config.userSettings.terminal;

  dsp = lib.generators.mkLuaInline;
  exec = cmd: dsp "hl.dsp.exec_cmd(${lib.generators.toLua { } cmd})";
  resize = x: y: dsp "hl.dsp.window.resize({ x = ${toString x}, y = ${toString y}, relative = true })";
  bind = keys: description: dispatcher: opts: {
    _args = [ keys dispatcher ({ inherit description; } // opts) ];
  };
  noctalia = lib.getExe config.programs.noctalia.package;

  portalPipewireDropin = ''
    [Unit]
    PartOf=pipewire.service
    After=pipewire.service
  '';

  # Reads bind descriptions at runtime so the cheatsheet can't drift from the actual binds.
  keybindsHint = pkgs.writeShellApplication {
    name = "keybinds-hint";
    runtimeInputs = with pkgs; [
      hyprland
      jq
      gawk
      less
      coreutils
    ];
    text = ''
      hyprctl binds -j \
        | jq -r '.[] | select(.description != "") | [.modmask, .key, .description] | @tsv' \
        | gawk -F'\t' '
            # Catppuccin Mocha
            BEGIN {
              mauve    = "\033[38;2;203;166;247m"
              blue     = "\033[38;2;137;180;250m"
              text     = "\033[38;2;205;214;244m"
              subtext  = "\033[38;2;127;132;156m"
              overlay  = "\033[38;2;88;91;112m"
              bold     = "\033[1m"
              reset    = "\033[0m"
            }
            function mods(m,   s) {
              s = ""
              if (and(m, 64)) s = s "SUPER+"
              if (and(m,  4)) s = s "CTRL+"
              if (and(m,  8)) s = s "ALT+"
              if (and(m,  1)) s = s "SHIFT+"
              return s
            }
            function rank(g,   c) {
              if (g == "No modifier") return 900
              c = gsub(/\+/, "+", g)
              return (g ~ /^SUPER/ ? 0 : 100) + c
            }
            {
              combo = mods($1)
              group = combo
              sub(/\+$/, "", group)
              if (group == "") group = "No modifier"
              if (!(group in seen)) { seen[group] = 1; order[++groups] = group }
              n[group]++
              keys[group, n[group]]  = combo $2
              descs[group, n[group]] = $3
            }
            END {
              # SUPER-first, then fewest modifiers; bare keys (media/function) sink to the end.
              for (i = 1; i <= groups; i++)
                for (j = i + 1; j <= groups; j++) {
                  a = order[i]; b = order[j]
                  ra = rank(a); rb = rank(b)
                  if (rb < ra) { order[i] = b; order[j] = a }
                }

              printf "\n  %s%s╭─────────────────────────────────────────────╮%s\n", bold, mauve, reset
              printf "  %s%s│%s  %sKeybinds%s                                   %s%s│%s\n", bold, mauve, reset, bold text, reset, bold, mauve, reset
              printf "  %s%s╰─────────────────────────────────────────────╯%s\n", bold, mauve, reset

              for (i = 1; i <= groups; i++) {
                g = order[i]
                printf "\n  %s%s%s%s\n", bold, blue, g, reset
                printf "  %s────────────────────────────────────────────────%s\n", overlay, reset
                for (k = 1; k <= n[g]; k++)
                  printf "    %s%-24s%s %s%s%s\n", mauve, keys[g, k], reset, text, descs[g, k], reset
              }
              printf "\n  %s/ search   q or Esc to close%s\n\n", subtext, reset
            }
          ' \
        | less -R --no-init --quit-if-one-screen --tilde
    '';
  };
in
{
  home.packages = with pkgs; [
    networkmanagerapplet
    playerctl
    brightnessctl
    pavucontrol
    wl-clipboard
    hyprpicker
    hyprsunset
    libnotify
    # The share picker's Region tab and xdph screenshots shell out to these; missing, the picker exits.
    slurp
    grim
  ];

  xdg.userDirs = {
    enable = true;
    setSessionVariables = true;
  };

  # gpu-session-mode comes from the dGPU attached/detached logins (system/home/wm/gpu_session.nix).
  # Attached holds the 5080 until logout; detached never opens it; unset (plain uwsm) is iGPU-first
  # with the 5080 secondary so SteamVR can still lease DP-3.
  # AQ_NO_MODIFIERS lets the iGPU import dGPU-rendered frames (else offloaded games are black), but
  # nvidia-modeset rejects those linear buffers ("planePitch ... surface registration") on 5080 scanout.
  # aquamarine takes AQ_DRM_DEVICES literally (an absent node strands the greeter) and needs NVIDIA's
  # EGL for the 5080 renderer ("DRI2: failed to load driver" under the mesa-only pin).
  xdg.configFile."uwsm/env-hyprland".text = ''
    mode=$(cat "$XDG_RUNTIME_DIR/gpu-session-mode" 2>/dev/null || true)
    if [ "$mode" = attached ] && [ -e /dev/dri/rtx5080 ]; then
      AQ_DRM_DEVICES=/dev/dri/rtx5080
      ${gpuEnv.preferDgpu}
    elif [ "$mode" != detached ] && [ -e /dev/dri/rtx5080 ]; then
      AQ_DRM_DEVICES=/dev/dri/amd-igpu:/dev/dri/rtx5080
      export __EGL_VENDOR_LIBRARY_FILENAMES=${gpuEnv.dgpuEgl}
    else
      AQ_DRM_DEVICES=/dev/dri/amd-igpu
    fi
    [ "$mode" = attached ] || export AQ_NO_MODIFIERS=1
    export AQ_DRM_DEVICES
  '';

  # The Apple TV cast captures the G95NC itself (app/other/sunshine.nix): Hyprland 0.56.2 aborts
  # (CHyprOpenGLImpl::begin assert) when Sunshine captures a headless output. cast-on fullscreens
  # Big Picture so Megapicker packs land on the streamed screen.
  programs.zsh.shellAliases = {
    cast-on = ''hyprctl dispatch 'hl.dsp.focus({ window = "title:^(Steam Big Picture Mode)$" })' && hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "maximized" })' '';
  };

  wayland.windowManager.hyprland = {
    enable = true;
    systemd.enable = false; # uwsm owns the session
    configType = "lua";

    settings = {
      # The G95NC is cabled twice under one desc; last match wins, so desc catches the 5080's DP
      # cable (connector number varies per boot) and HDMI-A-1 overrides it for the iGPU cable, whose
      # EDID tops out at 5120x1440@60. 240Hz on DP needs UHBR20.
      monitor = [
        { output = "desc:Samsung Electric Company Odyssey G95NC"; mode = "7680x2160@240"; position = "0x0"; scale = 1.25; vrr = 2; bitdepth = 10; cm = "hdr"; }
        { output = "HDMI-A-1"; mode = "5120x1440@60"; position = "0x0"; scale = 1; vrr = 2; }
      ];

      # AQ_DRM_DEVICES/AQ_NO_MODIFIERS depend on the session's GPU, so they live in uwsm/env-hyprland.
      env = { _args = [ "AQ_MGPU_NO_EXPLICIT" "1" ]; };

      config = {
        # Sharp instead of blurry-upscaled at 1.25, but XWayland apps must scale themselves.
        xwayland.force_zero_scaling = true;

        input = {
          kb_layout = "iso_us";
          accel_profile = "flat";
          sensitivity = 0;
          # In-game sensitivity sliders are inert without this; flat at sensitivity 0 is not a no-op.
          force_no_accel = true;
          follow_mouse = 1;
        };

        general = {
          gaps_in = 4;
          gaps_out = 8;
          border_size = 2;
          layout = "dwindle";
        };

        decoration = {
          rounding = 10;
          blur.enabled = true;
        };

        misc = {
          disable_hyprland_logo = true;
          disable_splash_rendering = true;
        };

        # XWayland games spam "cursorImage request" every frame; main-thread logging hitches them.
        debug.disable_logs = true;
      };

      # Full-screen slides repaint all 7680x2160 per frame and stutter the 610M iGPU (covers specialWorkspace too).
      animation = [ { leaf = "workspaces"; enabled = false; } ];

      window_rule = [
        { match.title = "FreeRDP:.*"; float = true; stay_focused = true; }
        { match.title = "^Keybinds$"; float = true; size = "900 700"; center = true; }
        { match.class = "^it\\.catboy\\.ripdrag$"; pin = true; move = "cursor_x-(window_w*0.5) cursor_y-(window_h*0.5)"; }
        # Exempt LG from the monitor's vrr 2; tiled, it is recomposited into HDR every frame.
        { match.class = "^looking-glass-client$"; no_vrr = true; fullscreen = true; }
        # FL's titleless 800x800 WebView host window shows under Wine and closing it quits FL.
        # Drop if FL stops spawning it.
        { match = { class = "^fl64.exe$"; title = "^$"; }; workspace = "special:flhidden silent"; }
        { match = { class = "^fl64.exe$"; title = "^FL Studio"; }; maximize = true; }
        { match = { class = "^steam$"; title = "^Steam Big Picture Mode$"; }; fullscreen = true; }
        # Client state 0: told it's fullscreen, the Megapicker insets its content and Wine paints a
        # frame into the gap. Tested on GE-Proton; Proton 11.0 also drew a caption.
        { match.class = "^steam_app_2828500$"; fullscreen_state = "2 0"; }
      ];

      bind = [
        # Esc closes only this window; "esc" is rejected as invalid.
        (bind "SUPER + slash" "Show this keybind list" (exec "${terminal} --title=Keybinds --window-padding-x=18 --window-padding-y=14 --window-decoration=none --keybind=escape=close_surface -e ${lib.getExe keybindsHint}") { })

        (bind "SUPER + Q" "Close window" (dsp "hl.dsp.window.close()") { })
        (bind "ALT + F4" "Close window" (dsp "hl.dsp.window.close()") { })
        (bind "SUPER + W" "Toggle floating" (dsp "hl.dsp.window.float()") { })
        (bind "SUPER + G" "Toggle group" (dsp "hl.dsp.group.toggle()") { })
        (bind "SUPER + J" "Toggle split direction" (dsp ''hl.dsp.layout("togglesplit")'') { })
        (bind "SUPER + SHIFT + F11" "Fullscreen" (dsp "hl.dsp.window.fullscreen()") { })

        (bind "SUPER + T" "Terminal" (exec terminal) { })
        (bind "SUPER + E" "File manager" (exec "luciole") { })
        (bind "SUPER + C" "Editor" (exec "codium") { })
        (bind "SUPER + B" "Browser" (exec "helium") { })
        (bind "SUPER + I" "Bitwarden picker" (exec "rofi-rbw") { })

        (bind "SUPER + Left" "Focus left" (dsp ''hl.dsp.focus({ direction = "left" })'') { })
        (bind "SUPER + Right" "Focus right" (dsp ''hl.dsp.focus({ direction = "right" })'') { })
        (bind "SUPER + Up" "Focus up" (dsp ''hl.dsp.focus({ direction = "up" })'') { })
        (bind "SUPER + Down" "Focus down" (dsp ''hl.dsp.focus({ direction = "down" })'') { })
        (bind "ALT + Tab" "Cycle windows" (dsp "hl.dsp.window.cycle_next()") { })

        (bind "SUPER + S" "Toggle scratchpad" (dsp "hl.dsp.workspace.toggle_special()") { })
        (bind "SUPER + SHIFT + S" "Move to scratchpad" (dsp ''hl.dsp.window.move({ workspace = "special" })'') { })
        (bind "SUPER + CONTROL + Right" "Next workspace" (dsp ''hl.dsp.focus({ workspace = "r+1" })'') { })
        (bind "SUPER + CONTROL + Left" "Previous workspace" (dsp ''hl.dsp.focus({ workspace = "r-1" })'') { })
        (bind "SUPER + CONTROL + Down" "First empty workspace" (dsp ''hl.dsp.focus({ workspace = "empty" })'') { })
        # Hyprland 0.56 fixed a long-standing inversion, so mouse_down is now physical scroll-down.
        (bind "SUPER + mouse_down" "Previous workspace" (dsp ''hl.dsp.focus({ workspace = "e-1" })'') { })
        (bind "SUPER + mouse_up" "Next workspace" (dsp ''hl.dsp.focus({ workspace = "e+1" })'') { })

        (bind "SUPER + A" "App launcher" (exec "${noctalia} msg panel-toggle launcher") { })
        (bind "SUPER + TAB" "Window switcher" (exec "${noctalia} msg window-switcher") { })
        (bind "SUPER + V" "Clipboard history" (exec "${noctalia} msg panel-toggle clipboard") { })
        (bind "SUPER + D" "Drag copied files" (exec "drag-clipboard") { })
        (bind "SUPER + N" "Control centre" (exec "${noctalia} msg panel-toggle control-center") { })
        (bind "SUPER + L" "Lock screen" (exec "${noctalia} msg session lock") { })
        (bind "CONTROL + ALT + Delete" "Session menu" (exec "${noctalia} msg panel-toggle session") { })
        (bind "SUPER + SHIFT + W" "Wallpaper picker" (exec "${noctalia} msg panel-toggle wallpaper") { })
        (bind "SUPER + ALT + Right" "Next wallpaper" (exec "${noctalia} msg wallpaper-next") { })
        (bind "SUPER + ALT + Left" "Previous wallpaper" (exec "${noctalia} msg wallpaper-previous") { })
        (bind "SUPER + P" "Screenshot region" (exec "${noctalia} msg screenshot-region") { })
        (bind "SUPER + ALT + P" "Screenshot all monitors" (exec "${noctalia} msg screenshot-fullscreen") { })
        (bind "Print" "Screenshot all monitors" (exec "${noctalia} msg screenshot-fullscreen") { })
        (bind "SUPER + SHIFT + P" "Colour picker" (exec "hyprpicker -an") { })

        (bind "SUPER + mouse:272" "Drag to move window" (dsp "hl.dsp.window.drag()") { mouse = true; })
        (bind "SUPER + mouse:273" "Drag to resize window" (dsp "hl.dsp.window.resize()") { mouse = true; })
        (bind "SUPER + Z" "Hold to move window" (dsp "hl.dsp.window.drag()") { mouse = true; })
        (bind "SUPER + X" "Hold to resize window" (dsp "hl.dsp.window.resize()") { mouse = true; })

        (bind "SUPER + SHIFT + Right" "Grow window right" (resize 30 0) { repeating = true; })
        (bind "SUPER + SHIFT + Left" "Shrink window left" (resize (-30) 0) { repeating = true; })
        (bind "SUPER + SHIFT + Up" "Shrink window up" (resize 0 (-30)) { repeating = true; })
        (bind "SUPER + SHIFT + Down" "Grow window down" (resize 0 30) { repeating = true; })

        # Bare -> Spotify's own MPRIS volume/transport, SUPER -> the system sink via noctalia.
        (bind "XF86AudioPlay" "Spotify play / pause" (exec "${lib.getExe spotifyOsd} playpause") { locked = true; })
        (bind "XF86AudioPause" "Spotify play / pause" (exec "${lib.getExe spotifyOsd} playpause") { locked = true; })
        (bind "XF86AudioNext" "Spotify next track" (exec "playerctl -p spotify,%any next") { locked = true; })
        (bind "XF86AudioPrev" "Spotify previous track" (exec "playerctl -p spotify,%any previous") { locked = true; })
        (bind "XF86AudioMute" "Mute Spotify only" (exec "${lib.getExe spotifyOsd} mute") { locked = true; })
        (bind "SUPER + XF86AudioPlay" "Play / pause any player" (exec "playerctl play-pause") { locked = true; })
        (bind "SUPER + XF86AudioPause" "Play / pause any player" (exec "playerctl play-pause") { locked = true; })
        (bind "SUPER + XF86AudioNext" "Next track any player" (exec "playerctl next") { locked = true; })
        (bind "SUPER + XF86AudioPrev" "Previous track any player" (exec "playerctl previous") { locked = true; })
        (bind "SUPER + XF86AudioMute" "Mute system output" (exec "${noctalia} msg volume-mute") { locked = true; })
        (bind "XF86AudioMicMute" "Mute microphone" (exec "${noctalia} msg mic-mute") { locked = true; })

        (bind "XF86AudioRaiseVolume" "Spotify volume up" (exec "${lib.getExe spotifyOsd} up") { locked = true; repeating = true; })
        (bind "XF86AudioLowerVolume" "Spotify volume down" (exec "${lib.getExe spotifyOsd} down") { locked = true; repeating = true; })
        (bind "SUPER + XF86AudioRaiseVolume" "System volume up" (exec "${noctalia} msg volume-up") { locked = true; repeating = true; })
        (bind "SUPER + XF86AudioLowerVolume" "System volume down" (exec "${noctalia} msg volume-down") { locked = true; repeating = true; })
        # noctalia's brightness-set is absolute and rejects negatives; its OSD still picks these up.
        (bind "XF86MonBrightnessUp" "Brightness up" (exec "brightnessctl set 5%+") { locked = true; repeating = true; })
        (bind "XF86MonBrightnessDown" "Brightness down" (exec "brightnessctl set 5%-") { locked = true; repeating = true; })
      ]
      ++ builtins.concatMap (
        n:
        let
          ws = if n == "0" then "10" else n;
        in
        [
          (bind "SUPER + ${n}" "Go to workspace ${ws}" (dsp "hl.dsp.focus({ workspace = ${ws} })") { })
          (bind "SUPER + SHIFT + ${n}" "Move window to workspace ${ws}" (dsp "hl.dsp.window.move({ workspace = ${ws} })") { })
          (bind "SUPER + ALT + ${n}" "Move window to workspace ${ws} silently" (dsp "hl.dsp.window.move({ workspace = ${ws}, follow = false })") { })
        ]
      ) [ "1" "2" "3" "4" "5" "6" "7" "8" "9" "0" ];
    };

    # Discord reopens its screencast session every second or so; without a restore token each one
    # is another share picker.
    xdph.settings.screencopy.allow_token_by_default = true;

    extraConfig = ''
      hl.on("hyprland.start", function()
        hl.exec_cmd("kdeconnect-indicator")
        hl.exec_cmd("${lib.getExe workspaceOneLayout}")
        hl.exec_cmd("thunderbird", { workspace = "special silent" })
        hl.exec_cmd("systemctl --user start spotify-notify.service")
        hl.exec_cmd("systemctl --user start osu-noctalia-dnd.service")
      end)
    '';
  };

  # The portals never reconnect after a PipeWire restart; the stream silently goes nowhere.
  xdg.configFile."systemd/user/xdg-desktop-portal.service.d/pipewire.conf".text = portalPipewireDropin;
  xdg.configFile."systemd/user/xdg-desktop-portal-hyprland.service.d/pipewire.conf".text = portalPipewireDropin;
}
