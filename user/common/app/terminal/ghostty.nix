{ config, ... }:

{
  # noctalia otherwise picks whichever candidate terminal it finds on PATH first.
  home.sessionVariables.TERMINAL = config.userSettings.terminal;

  programs.ghostty = {
    enable = true;
    settings = {
      # Ghostty's bundled theme names are capitalised and spaced; the slug form silently fails.
      theme = "Catppuccin Mocha";
      background-opacity = 0.75;
      font-family = "JetBrainsMono Nerd Font";
      confirm-close-surface = false;
      # Default shift+insert pastes PRIMARY while ctrl+insert copies to the clipboard.
      keybind = [ "shift+insert=paste_from_clipboard" ];
    };
  };
}
