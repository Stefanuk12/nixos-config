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
    Service.ExecStart = "${lib.getExe' pkgs.openssh "ssh-agent"} -D -t 7200 -a %t/ssh-agent-pq.socket";
    Install.WantedBy = [ "default.target" ];
  };
}
