{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  python3,
  makeWrapper,
}:
let
  python = python3.withPackages (ps: [ ps.mutagen ]);
in
stdenvNoCC.mkDerivation {
  pname = "spotify-local-flac";
  version = "0-unstable-2026-09-15";

  src = fetchFromGitHub {
    owner = "Wandersport";
    repo = "spotify-local-flac";
    rev = "5a47983cd848814099091fa88d2483b3b58b249f";
    hash = "sha256-s01vfjmwLE9hlgnKEU7kw9ZbdI4hrZp99TJoc+03pcI=";
  };

  nativeBuildInputs = [ makeWrapper ];

  # The committed spicetify/ bundles are scripts/build.py output; installed as-is.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/spotify-local-flac $out/bin
    cp -r server spicetify $out/share/spotify-local-flac/
    makeWrapper ${python}/bin/python3 $out/bin/spotify-local-flac-server \
      --add-flags $out/share/spotify-local-flac/server/main.py \
      --set PYTHONUNBUFFERED 1
    runHook postInstall
  '';

  meta = {
    description = "Spicetify app and localhost companion that plays local FLAC/WAV inside Spotify";
    homepage = "https://github.com/Wandersport/spotify-local-flac";
    license = lib.licenses.mit;
    mainProgram = "spotify-local-flac-server";
  };
}
