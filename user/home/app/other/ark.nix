{ pkgs, ... }:

{
  # p7zip/unrar: libarchive alone can't open password-protected archives in Ark.
  home.packages = with pkgs; [
    kdePackages.ark
    p7zip
    unrar
  ];
}
