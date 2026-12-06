{ inputs, config, ... }:

let
  bwSecret =
    key: attrs:
    {
      sopsFile = ../../../../secrets/home/bitwarden.yaml;
      inherit key;
      mode = "0400";
    }
    // attrs;
in
{
  imports = [
    inputs.rbw-fetch.nixosModules.default
  ];

  sops.secrets."bw/master_password" = bwSecret "master_password" {
    # For pinentry-smart's non-interactive `rbw unlock`.
    owner = "stefan";
  };
  sops.secrets."bw/email" = bwSecret "email" {
    # For the rbw-config home-manager activation.
    owner = "stefan";
  };
  sops.secrets."bw/api_client_id" = bwSecret "api_client_id" { };
  sops.secrets."bw/api_client_secret" = bwSecret "api_client_secret" { };

  rbw-fetch = {
    emailFile = config.sops.secrets."bw/email".path;
    masterPasswordFile = config.sops.secrets."bw/master_password".path;
    apiClientIdFile = config.sops.secrets."bw/api_client_id".path;
    apiClientSecretFile = config.sops.secrets."bw/api_client_secret".path;
  };
}