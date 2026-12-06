{ inputs, ... }:

{
  imports = [ inputs.ancs4linux.nixosModules.default ];

  services.usbmuxd.enable = true;

  services.ancs4linux = {
    enable = true;
    advertisingName = "stefan_pc";
    user = "stefan";
  };
}
