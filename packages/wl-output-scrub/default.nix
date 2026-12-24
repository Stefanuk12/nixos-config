{ lib, rustPlatform }:

rustPlatform.buildRustPackage {
  pname = "wl-output-scrub";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./src ];
  };

  cargoLock.lockFile = ./Cargo.lock;

  meta = {
    description = "Transparent Wayland proxy that scrubs monitor make/model/serial from wl_output events";
    mainProgram = "wl-output-scrub";
    license = with lib.licenses; [ mit asl20 ];
  };
}
