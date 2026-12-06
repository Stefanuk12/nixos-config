{ lib, rustPlatform, pkg-config, installShellFiles, bash, openssl, systemd, libusb1, hidapi }:

let
  # fetchGit at eval time lets cargoLock read Cargo.lock from the tree: a PR bump is just `rev`.
  src = builtins.fetchGit {
    url = "https://github.com/doy/rbw";
    ref = "refs/pull/334/head";
    rev = "02471b8a798e8021a10ff6799f7e997a71a4070a";
  };
in
rustPlatform.buildRustPackage {
  pname = "rbw";
  version = "pr334-webauthn";
  inherit src;

  cargoLock.lockFile = "${src}/Cargo.lock";

  buildFeatures = [ "webauthn" ];

  # bindgenHook: fido-hid-rs needs libclang.
  nativeBuildInputs = [ pkg-config installShellFiles rustPlatform.bindgenHook ];
  buildInputs = [ bash openssl systemd libusb1 hidapi ];

  doCheck = false;

  postInstall = ''
    install -Dm755 -t $out/bin bin/git-credential-rbw
    installShellCompletion --cmd rbw \
      --bash <($out/bin/rbw gen-completions bash) \
      --fish <($out/bin/rbw gen-completions fish) \
      --nushell <($out/bin/rbw gen-completions nushell) \
      --zsh <($out/bin/rbw gen-completions zsh)
  '';

  meta = {
    description = "Unofficial Bitwarden CLI, with WebAuthn 2FA from PR #334";
    homepage = "https://github.com/doy/rbw/pull/334";
    license = lib.licenses.mit;
    mainProgram = "rbw";
  };
}
