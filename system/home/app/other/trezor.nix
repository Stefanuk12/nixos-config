{ pkgs, ... }:

{
  services.udev.packages = [ pkgs.trezor-udev-rules ];
  # The rules set GROUP="trezord"; access itself comes from uaccess.
  users.groups.trezord = { };
}
