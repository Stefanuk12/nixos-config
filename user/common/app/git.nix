{
  config,
  pkgs,
  username,
  ...
}:
let
  userSettings = config.userSettings;
in
{
  home.packages = with pkgs; [
    git-credential-manager
    pass-git-helper
  ];

  sops.secrets."gh_pub_read_pat" = {
    key = "token";
    sopsFile = ../../../secrets/common/gh_pub_read_pat.yaml;
  };

  sops.templates."nix-access-tokens".content =
    "access-tokens = github.com=${config.sops.placeholder.gh_pub_read_pat}";

  nix.package = pkgs.nix;
  nix.extraOptions = ''
    !include ${config.sops.templates."nix-access-tokens".path}
  '';

  programs.password-store = {
    enable = true;
    settings = {
      PASSWORD_STORE_DIR = "$XDG_DATA_HOME/password-store";
    };
  };
  programs.git.enable = true;
  programs.git.settings = {
    init.defaultBranch = "main";
    safe.directory = "/home/" + username + "/.dotfiles";
    user.name = userSettings.name;
    user.email = userSettings.email;
    credential = {
      helper = "manager";
      credentialStore = "cache";
    };
    credential."https://github.com" = {
      username = userSettings.ghUsername;
    };
  };
}
