{ config, pkgs, ... }:
let
  shellAliases = {
    ls = "eza --icons -l -T -L=1";
    rb-home = "nixos-rebuild switch --sudo --flake ~/.dotfiles#home --option eval-cache false";
    hm-stefan-home = "home-manager switch --flake ~/.dotfiles#stefan@home --option eval-cache false";
    hows-my-gpu = "sh " + ./../../../../system/home/app/virtualisation/scripts/hows-my-gpu.sh;
    dgpu-enable = "sh " + ./../../../../system/home/app/virtualisation/scripts/dgpu-enable.sh;
    dgpu-disable = "sh " + ./../../../../system/home/app/virtualisation/scripts/dgpu-disable.sh;

    yt = "getmedia";
    ytm = "getmedia -t mp3";
  };
in
{
  programs.tmux.enable = true;

  programs.zsh = {
    inherit shellAliases;

    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    # Off, every exit rewrites the whole file; a crash mid-rewrite leaves a NUL hole and zsh drops
    # everything past it as "corrupt history file".
    history.append = true;

    # Pins the pre-26.05 default; moving it strands sessions holding a stale ZDOTDIR without config.
    dotDir = config.home.homeDirectory;
  };

  home.packages = with pkgs; [
    eza
    # lspci and fuser for the dgpu-*/hows-my-gpu scripts.
    pciutils
    psmisc
  ];
}
