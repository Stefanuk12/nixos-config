{ config, inputs, ... }:

let
  # Connector name, not a Hyprland monitor ID; empty lists fall back to the first output enumerated.
  mainMonitor = config.userSettings.mainMonitor;
in
{
  imports = [ inputs.noctalia.homeModules.default ];

  programs.noctalia = {
    enable = true;
    systemd.enable = true;

    settings = {
      shell = {
        font_family = "Arimo Nerd Font";
        polkit_agent = true;

        # noctalia.service restarts on every config change (X-Restart-Triggers), killing its children.
        launch_apps_as_systemd_services = true;

        # pkexec into the greeter's sync.toml; login.nix allows it without a password.
        greeter_sync.auto_sync = true;
        clipboard_enabled = true;
      };

      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Catppuccin";
      };

      bar.main = {
        position = "top";

        # Spans the middle two of four tiled columns on the 6144-logical-px ultrawide:
        # (6144 - 2*gaps_out - 3*2*gaps_in) / 4 = 1526, + gaps → 1542. Recompute if hyprland.nix gaps change.
        margin_ends = 1542;

        # capsule_radius unset = automatic full-pill radius.
        capsule = true;

        # Each side slot is capped at (bar - centre)/2 and clips, so the centre must stay narrow.
        start = [ "launcher" "clock" "media" ];
        center = [ "workspaces" ];
        end = [
          "group:resources"
          "tray"
          "group:hardware"
          "group:shell"
        ];

        capsule_group = [
          {
            id = "resources";
            members = [ "cpu" "ram" ];
          }
          {
            id = "hardware";
            members = [ "network" "bluetooth" "volume" ];
          }
          {
            id = "shell";
            # No clipboard or wallpaper button: SUPER+V and SUPER+SHIFT+W cover both.
            members = [ "notifications" "control-center" "session" ];
          }
        ];
      };

      # std::format chrono syntax, not bare strftime — the spec goes inside "{: }".
      widget.clock = {
        format = "{:%A %d %B %Y · %H:%M}";
        tooltip_format = "{:%H:%M:%S  ·  week %V}";
      };

      widget.network.show_label = false;

      widget.media = {
        # The default "none" hard-clips and squares the cap; a wider widget overflows the row instead.
        title_scroll = "always";
        max_length = 300;
        hide_when_no_media = true;
      };

      # Empty falls back to ~/Pictures, so next/previous and the picker cycle through screenshots.
      wallpaper.directory = "${config.home.homeDirectory}/Pictures/Wallpapers";

      system.monitor.enabled = true;

      # Declared for a stable id; the OAuth token lives in the Secret Service (sign in via Settings -> Calendar).
      calendar = {
        enabled = true;
        refresh_minutes = 15;
        account.google = {
          type = "google";
          name = "Google";
        };
      };

      osd = {
        monitors = [ mainMonitor ];
        # The bare media keys already draw their own popup via spotify-osd.
        kinds.media = false;
      };

      dock.monitors = [ mainMonitor ];

      notification = {
        enable_daemon = true;
        monitors = [ mainMonitor ];
        position = "top_center";
      };

      # No monitors list: an explicit one leaves every other output unlocked.
      lockscreen.enabled = true;

      idle.behavior = {
        lock = {
          timeout = 900;
          action = "lock";
          enabled = true;
        };
        screen-off = {
          timeout = 1200;
          action = "screen_off";
          enabled = false;
        };
      };
    };
  };
}
