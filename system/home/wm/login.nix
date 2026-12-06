{ inputs, pkgs, ... }:

{
  imports = [ inputs.noctalia-greeter.nixosModules.default ];

  services.displayManager.noctalia-greeter = {
    enable = true;
    # The dGPU node is on the seat (PSVR2 lease), so the greeter compositor would open it and pin
    # nvidia_drm after logout, blocking dgpu-disable. Also covers sunshine_greeter.nix.
    package = pkgs.symlinkJoin {
      name = "noctalia-greeter-igpu";
      paths = [ inputs.noctalia-greeter.packages.${pkgs.stdenv.hostPlatform.system}.default ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/noctalia-greeter-compositor --set WLR_DRM_DEVICES /dev/dri/amd-igpu
      '';
    };
    settings = {
      # Picker label, not the .desktop id.
      session.default = "Hyprland (dGPU detached)";
      user.default = "stefan";

      # The G95NC's EDID-preferred HDMI mode is a stretched 3840x1080; amdgpu has no FRL, so 60Hz max.
      output = {
        width = 5120;
        height = 1440;
        refresh_rate = 60;
      };

      appearance = {
        # A named builtin or a full [appearance.palette] would override greeter_sync's values.
        scheme = "Synced";
        theme_mode = "dark";
      };

      # Not iso_us: greetd has no XKB_CONFIG_ROOT for extraLayouts, and a failed layout locks you out.
      keyboard.layout = "us";

      cursor = {
        theme = "Bibata-Modern-Ice";
        size = 24;
      };
    };
  };

  # noctalia keeps the Google Calendar OAuth token in the Secret Service; unlocked at login via PAM.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;

  # Shipped as auth_admin, and greeter_sync.auto_sync fires it on every wallpaper change, which
  # prompted for a password each time. It only runs the greeter's apply-appearance --sync.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.noctalia.greeter.sync-appearance" &&
          subject.user == "stefan" && subject.local && subject.active) {
        return polkit.Result.YES;
      }
    });
  '';

  environment.systemPackages = [ pkgs.bibata-cursors ];
}
