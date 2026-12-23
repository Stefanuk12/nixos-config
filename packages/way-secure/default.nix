{ lib, rustPlatform, fetchgit }:

rustPlatform.buildRustPackage {
  pname = "way-secure";
  version = "0.1.0-unstable-2026-12-23";

  src = fetchgit {
    url = "https://git.sr.ht/~whynothugo/way-secure";
    rev = "52679bff7ed5c966fa87e4e3100a8da32452e571";
    hash = "sha256-fUK5y4U/g3nGnGSPwHykAok0VfddY4Sp/QItd3u5Ers=";
  };

  cargoLock.lockFile = ./Cargo.lock;

  meta = {
    description = "Create Wayland security contexts via security_context_v1";
    homepage = "https://git.sr.ht/~whynothugo/way-secure";
    license = lib.licenses.isc;
    mainProgram = "way-secure";
  };
}
