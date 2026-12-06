{
  pkgs,
  config,
  lib,
  ...
}:
{
  boot.kernelPackages = lib.mkForce pkgs.linuxPackages_latest; # in-tree btmtk MT6639 (MT7927 BT) lands in 7.1
  # IOMMU params, vfio-pci ids and the initrd vfio modules come from barelyMetal.vfio; the softdeps
  # keep nvidia/nouveau off the dGPU first.
  boot.extraModprobeConfig = ''
    options kvm_amd nested=1
    options v4l2loopback exclusive_caps=1 card_label="OBS Virtual Camera"

    softdep nvidia pre: vfio-pci
    softdep nouveau pre: vfio-pci
    softdep drm pre: vfio-pci
  '';
  boot.kernelParams = [
    "video=HDMI-A-2:d"
  ];
  boot.initrd.kernelModules = [
    "i2c_dev"
    "ddcci_backlight"
  ];
  boot.extraModulePackages = [
    config.boot.kernelPackages.ddcci-driver
  ];
}
