{ inputs, lib, pkgs, ... }:

let
  pkg = pkgs.spotify-local-flac;
  share = "${pkg}/share/spotify-local-flac/spicetify";

  # The token has to be baked into the extension, so it lands in the store either way. It must
  # not be derived from anything in flake.lock: that file is public.
  token = lib.removeSuffix "\n" (builtins.readFile (inputs.private + "/user/home/app/media/spotify-local-flac-token"));

  frontend = pkgs.runCommand "spotify-local-flac-frontend" { } ''
    cp -r ${share} $out
    chmod -R u+w $out
    for f in $out/Extensions/local-flac-player.js $out/CustomApps/local-flac/index.js; do
      substituteInPlace "$f" --replace-fail 'token: ""' 'token: "${token}"'
    done
  '';
in
{
  programs.spicetify = {
    enabledExtensions = [
      {
        src = "${frontend}/Extensions";
        name = "local-flac-player.js";
      }
    ];
    enabledCustomApps = [
      {
        src = "${frontend}/CustomApps/local-flac";
        name = "local-flac";
      }
    ];
  };

  # config.json is left unmanaged: the server rewrites it when folders are added in the UI.
  xdg.configFile."spotify-local-flac/token".text = token;

  systemd.user.services.spotify-local-flac = {
    Unit.Description = "Local FLAC/WAV companion server for Spotify";
    Service = {
      ExecStart = "${pkg}/bin/spotify-local-flac-server";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
