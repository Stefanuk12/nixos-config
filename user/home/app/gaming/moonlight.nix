{ pkgs, ... }:

{
  # Sunshine in the macOS VM is reached through slirp hostfwd rules.
  home.packages = [ pkgs.moonlight-qt ];
}
