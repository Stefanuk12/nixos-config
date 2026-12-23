{ ... }:

{
  services.flatpak = {
    remotes = [
      {
        name = "flathub";
        location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
      }
      {
        name = "pwsp";
        location = "https://arabianq.github.io/pipewire-soundpad/pwsp.flatpakrepo";
      }
    ];
    packages = [
      {
        appId = "ru.arabianq.pwsp//stable";
        origin = "pwsp";
      }
    ];
  };
}
