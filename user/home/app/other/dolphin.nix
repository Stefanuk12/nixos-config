{ pkgs, ... }:

{
  # p7zip/unrar: libarchive alone can't open password-protected archives in Ark.
  home.packages = with pkgs; [
    kdePackages.dolphin
    kdePackages.ark
    kdePackages.kio-extras
    p7zip
    unrar
  ];
}
