{ pkgs, ... }:

{
  # Both ship lib/app/desktop.jar; their launchers use their own store paths, so linking only
  # bin and share avoids the collision.
  home.packages = [
    (pkgs.buildEnv {
      name = "bisq";
      paths = [ pkgs.bisq1 pkgs.bisq2 ];
      pathsToLink = [ "/bin" "/share" ];
    })
  ];
}
