{ ... }:

{
  xdg.desktopEntries.noxira = {
    name = "Noxira";
    exec = "noxira-sandbox app";
    icon = "input-gaming";
    terminal = false;
    categories = [ "Game" ];
    settings.StartupWMClass = "noxira";
  };
}
