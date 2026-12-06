{ ... }:

{
  # sops-nix only derives sshKeyPaths from the host key while this is on; off, every secret fails
  # with "0 successful groups required, got 0".
  services.openssh.enable = true;

  # Pinned so toggling sshd can't break decryption.
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
}
