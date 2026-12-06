{ lib, pkgs, ... }:

let
  protonAddress = "stefanukpadd@protonmail.com";

  # Must match the bare username given to `hydroxide auth`.
  bridgeUser = "stefanukpadd";
in
{
  programs.aerc = {
    enable = true;

    extraConfig = {
      general = {
        # accounts.conf is a world-readable store symlink; safe, as passwords come from cred-cmds.
        unsafe-accounts-conf = true;
      };
      ui = {
        sidebar-width = 24;
        threading-enabled = true;
      };
    };

    extraAccounts = {
      Proton = {
        from = "Stefan <${protonAddress}>";

        # Plaintext loopback to hydroxide; nothing leaves the machine.
        source = "imap+insecure://${bridgeUser}@127.0.0.1:1143";
        outgoing = "smtp+insecure://${bridgeUser}@127.0.0.1:1025";

        source-cred-cmd = "${lib.getExe pkgs.rbw} get 'Proton hydroxide bridge'";
        outgoing-cred-cmd = "${lib.getExe pkgs.rbw} get 'Proton hydroxide bridge'";

        default = "INBOX";
        copy-to = "Sent";
        cache-headers = true;
      };
    };
  };

  # Third-party Proton bridge; the official one needs a paid plan.
  home.packages = [ pkgs.hydroxide ];

  # Restart-loops until authed once, with the SAME -app-version flag:
  #   rbw get 'Proton account' | hydroxide -app-version web-mail@5.0.124.7 auth stefanukpadd@proton.me
  systemd.user.services.hydroxide = {
    Unit = {
      Description = "hydroxide ProtonMail bridge";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      # Default "Other" version trips Proton's 9001 CAPTCHA; bump from web's x-pm-appversion if rejected.
      ExecStart = "${lib.getExe pkgs.hydroxide} -app-version web-mail@5.0.125.8 serve";
      Restart = "on-failure";
      RestartSec = 10;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
