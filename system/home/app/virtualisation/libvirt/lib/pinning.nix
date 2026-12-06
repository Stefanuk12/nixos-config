# 9950X3D: SMT sibling of core N is CPU N+16. VMs get V-Cache CCD cores 2-7 (+18-23); the host
# keeps 0-1 (+16,17) for emulator/IO plus the whole freq CCD. For the full V-Cache CCD: cores = 8 in
# mkGamingVM.nix / osx-kvm-gpu.nix, vmCores = [ 0 16 1 17 2 18 3 19 4 20 5 21 6 22 7 23 ], hostCores = "8-15,24-31".
{
  # Ordered so each (core, SMT-sibling) pair is adjacent.
  vmCores = [ 2 18 3 19 4 20 5 21 6 22 7 23 ];

  # emulatorpin/iothreadpin, and what the qemu hook confines the host slices to.
  hostCores = "0-1,8-17,24-31";

  allCores = "0-31";
}
