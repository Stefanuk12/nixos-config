{ pkgs, osxKvm, ... }:

let
  vm = (import ../lib/mkMacOSVM.nix { inherit pkgs osxKvm; }) {
    name = "osx-kvm";
    uuid = "9a8f7c3e-2d4b-4a1c-9e6f-5b0c1d2e3f4a";

    plistOverrides = {
      Misc.Security = {
        # Upstream's "Secure" halts OpenCore: this image isn't vaulted.
        Vault = "Optional";
      };
    };
  };
in
{
  inherit (vm) domain configPlist;
}
