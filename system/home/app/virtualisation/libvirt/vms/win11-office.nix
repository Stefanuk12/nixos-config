# inputs is unused but kept for signature consistency with the other VMs.

{ inputs, pkgs }:

{
  name = "win11-office";
  uuid = "cad4ffc1-bd63-4faa-b0af-9f6740589f33";

  memory = 8;
  hugepages.enable = false;

  cpu = {
    cores = 4;
    threads = 2;
    clusters = 1;
    features = {
      require = [ "svm" "topoext" ];
      disable = [ ];
    };
  };

  # Stock QEMU needs stock OVMF (see mkGamingVM.nix).
  firmware = {
    code = "${pkgs.OVMFFull.fd}/FV/OVMF_CODE.fd";
    varsTemplate = "${pkgs.OVMFFull.fd}/FV/OVMF_VARS.ms.fd";
    varsPath = /var/lib/libvirt/qemu/nvram/win11-office_VARS.fd;
    secureBoot = true;   # Windows 11 requirement
  };

  hardening.enable = false;

  disks = [{
    file = /var/lib/libvirt/images/win11-office.qcow2;
    format = "qcow2";
    serial = "OFFICE00000000000001";
    boot = 1;
  }];

  # Attach a Windows ISO here on first install.
  cdroms = [ ];

  # mkWindowsVM forces video.model.type = "none"; extraDevices merges last, restoring a display.
  extraDevices = {
    video.model = {
      type = "qxl";
      ram = 65536;
      vram = 65536;
      vgamem = 16384;
      heads = 1;
      primary = true;
    };
  };

  lookingGlass.enable = false;

  network = {
    bridge = "br0";
    mac = "52:54:3a:20:c8:5f";
    model = "e1000e";
    pciBus = 10;
  };

  # Not pipewire, which ties the VM to a logged-in session; Parsec captures in-guest anyway.
  audio.backend = "spice";

  tpm = true; # Windows 11 requirement
  spice = true;

  governor.enable = false;

  # mkWindowsVM only emits <vcpu> when pinning, but libvirt rejects a count that mismatches <topology>.
  extraAttrs = {
    vcpu = { placement = "static"; count = 8; };
  };
}
