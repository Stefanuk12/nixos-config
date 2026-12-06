# Restores the auto-translate ungoogled strips from helium; pages go to translate.googleapis.com.
# Upstream ships no LICENSE file, hence no meta.license.
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

stdenvNoCC.mkDerivation {
  pname = "helium-autotranslate";
  version = "1.0-unstable-2026-07-27";

  src = fetchFromGitHub {
    owner = "HadiSoufi";
    repo = "autotranslate";
    rev = "465efb57a2acbe9ab3a52ef306e9d81fca1b95ad";
    hash = "sha256-i+b/dgZ5P6QFrpzEDx5IrLvqTCxsW3G6VxP2gZ38tLc=";
  };

  dontConfigure = true;
  dontBuild = true;

  # Google answers client=gtx with a 429 interstitial, so every translation silently no-ops;
  # dict-chrome-ex is what Chrome's own extension sends. Drop once upstream switches clients.
  postPatch = ''
    substituteInPlace src/background.js \
      --replace-fail "client: 'gtx'" "client: 'dict-chrome-ex'"
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r manifest.json icons src $out/
    runHook postInstall
  '';

  meta = {
    description = "Automatic page translation for helium and other ungoogled-chromium browsers";
    homepage = "https://github.com/HadiSoufi/autotranslate";
    platforms = lib.platforms.all;
  };
}
