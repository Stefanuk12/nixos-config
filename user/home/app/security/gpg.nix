{ lib, pkgs, ... }:

{
  programs.gpg.enable = true;
  services.gpg-agent = {
    enable = true;
    enableSshSupport = true;
    pinentry.package = pkgs.pinentry-qt;
    defaultCacheTtl = 3600;
    defaultCacheTtlSsh = 3600;
    maxCacheTtl = 7200;
    maxCacheTtlSsh = 7200;
  };
  home.sessionVariables = {
    SSH_AUTH_SOCK = "$(gpgconf --list-dirs agent-ssh-socket)";
  };

  # gpg-agent can't hold ML-DSA keys; ~/.ssh/config points only the post-quantum hosts here.
  systemd.user.services.ssh-agent-pq = {
    Unit.Description = "OpenSSH agent for the post-quantum SSH key";
    Service.ExecStart = "${lib.getExe' pkgs.openssh "ssh-agent"} -D -a %t/ssh-agent-pq.socket";
    Install.WantedBy = [ "default.target" ];
  };

  # Passphrase lives in gnome-keyring (unlocked by greetd PAM); store it once with
  # `secret-tool store --label='SSH id_mldsa44_ed25519' ssh-key id_mldsa44_ed25519`.
  systemd.user.services.ssh-agent-pq-load = {
    Unit = {
      Description = "Load the post-quantum SSH key from gnome-keyring";
      Requires = [ "ssh-agent-pq.service" ];
      After = [ "ssh-agent-pq.service" "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      # ssh-add re-asks askpass forever on a wrong passphrase.
      TimeoutStartSec = 30;
      Environment = [
        "SSH_AUTH_SOCK=%t/ssh-agent-pq.socket"
        "SSH_ASKPASS_REQUIRE=force"
        "SSH_ASKPASS=${pkgs.writeShellScript "ssh-askpass-keyring" ''
          exec ${lib.getExe' pkgs.libsecret "secret-tool"} lookup ssh-key id_mldsa44_ed25519
        ''}"
      ];
      ExecStart = "${lib.getExe' pkgs.openssh "ssh-add"} %h/.ssh/id_mldsa44_ed25519";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  home.packages = [ pkgs.libsecret ];
}
