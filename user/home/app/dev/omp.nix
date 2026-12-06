{ pkgs, lib, ... }:

let
  # omp (Bun.secrets) dlopens libsecret, libgobject and libglib by soname for `omp auth`
  # (gnome-keyring); NixOS has no global lib path.
  omp = pkgs.symlinkJoin {
    name = "oh-my-pi-wrapped";
    paths = [ pkgs.oh-my-pi ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/omp --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          pkgs.libsecret
          pkgs.glib
        ]
      }
    '';
  };
in
{
  home.packages = [ omp ];
}
