{ config, pkgs, inputs }:

let
  osxKvm = inputs.osx-kvm.lib.mkOsxKvm { inherit pkgs; };
in
{
  windows = {
    win11-base     = import ../vms/win11-base.nix     { inherit config pkgs; };
    win11-base-new = import ../vms/win11-base-new.nix { inherit config pkgs; };
    win11-base-new-lg = import ../vms/win11-base-new-lg.nix { inherit config pkgs; };
    win11-rblx     = import ../vms/win11-rblx.nix     { inherit config pkgs; };
    win11-rblx-ext = import ../vms/win11-rblx-ext.nix { inherit config pkgs; };
    win11-rblx-2   = import ../vms/win11-rblx-2.nix   { inherit config pkgs; };
    win11-office   = import ../vms/win11-office.nix   { inherit pkgs; };
    gaming         = import ../vms/gaming.nix         { inherit config pkgs; };
  };

  macOS = {
    osx-kvm      = import ../vms/osx-kvm.nix      { inherit pkgs osxKvm; };
    osx-kvm-gpu  = import ../vms/osx-kvm-gpu.nix  { inherit pkgs osxKvm; };
    osx-imessage = import ../vms/osx-imessage.nix { inherit inputs pkgs osxKvm; };
  };
}
