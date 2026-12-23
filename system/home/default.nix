{ ... }:
{
  imports = [
    ./app
    ./wm
    ./bluetooth
    ./lanzaboote.nix
    ./docker.nix
    ./openssh.nix
    ./tailscale.nix
    ./dns.nix
    ./power.nix
    ./iphone.nix
    ./openrazer.nix
    ./swap.nix
    ./thunderbolt.nix
    ./samba.nix
    ./ollama.nix
  ];
}
