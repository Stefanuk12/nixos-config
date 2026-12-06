{ pkgs, ... }:

{
  # trezorctl omitted: its py-evm dep is unsupported on python3.14.
  home.packages = [ pkgs.trezor-suite ];
}
