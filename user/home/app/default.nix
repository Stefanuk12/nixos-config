{ inputs, ... }:

{
  imports = [
    ./comms/discord.nix
    ./comms/discord_phoenix.nix
    ./comms/aerc.nix
    ./comms/thunderbird.nix
    ./comms/beeper.nix
    ./comms/teams.nix
    ./comms/telegram.nix
    ./browser/helium.nix
    ./security
    ./utils
    ./dev
    ./media
    ./virtualisation
    ./other
    ./gaming

    inputs.nix-flatpak.homeManagerModules.nix-flatpak
  ];

  # nix-flatpak's `enable` default reads osConfig, absent in standalone home-manager.
  services.flatpak.enable = true;
}
