{ inputs, pkgs, ... }:

{
  imports = [ inputs.helium.homeModules.default ];

  programs.helium = {
    enable = true;
    # Overlay package, so this and the exec-once launcher share one store path.
    package = pkgs.helium;
    # No `policies`: ExtensionInstallForcelist never downloads and blocks manual installs.
    # Must equal the overlay's flags in flake.nix: the module re-overrides the package with these,
    # so an empty list would drop them for `helium` on PATH.
    flags = [ "--load-extension=${pkgs.helium-autotranslate}" ];
  };

  # force: helium rewrites this file when registering as default browser.
  xdg.dataFile."applications/helium.desktop" = {
    source = "${pkgs.helium}/share/applications/helium.desktop";
    force = true;
  };

  xdg.mimeApps.enable = true;
  xdg.mimeApps.defaultApplications = {
    "text/html" = "helium.desktop";
    "x-scheme-handler/http" = "helium.desktop";
    "x-scheme-handler/https" = "helium.desktop";
  };
}
