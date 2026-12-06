{ pkgs, ... }:

{
  # Not scheme-medium: asymptote fails to build.
  home.packages = with pkgs; [
    (texliveSmall.withPackages (
      ps: with ps; [
        latexmk
        titlesec
        marvosym
        enumitem
        fancyhdr
        preprint
        # Bold small caps for the resume name.
        cm-super
      ]
    ))
  ];
}
