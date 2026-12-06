# Uses pkgs.qemu_kvm: barely-metal's patched qemu hangs macOS OVMF.

{ pkgs, osxKvm }:

{ name
, uuid
, memory   ? 4096                                       # MiB
, currentMemory ? memory                                # only matters with balloon
, balloon  ? false                                      # macOS has a balloon driver from Big Sur on.
, macAddress ? "52:54:00:c9:18:27"                     # iMessage expects it to match the SMBIOS ROM.
, sound    ? true                                       # false for guests started before the user's PipeWire exists.
, topology ? { sockets = 1; cores = 2; threads = 2; }
, pin      ? null                                       # { vmCores = [int]; hostCores = "..."; }
, hostdevs ? []                                         # [ { bus; slot; function; rom?; } ]; rom for a primary GPU whose option ROM OVMF can't read.
, spoofGpu ? null                                       # { aliasIdx; deviceId; }  decimal: libvirt's unsigned parser rejects 0x… literals
, evdev    ? []                                         # [ { dev; grab?; grabToggle?; repeat?; } ]
, portForwards ? []                                     # [ { proto = "tcp"|"udp"; from; to?; host?; guest?; } ]; host = bind address (default all), guest = first guest port (default from)
, profile         ? osxKvm.profiles.mp71
, extraKexts      ? [ ]
, extraKextBlocks ? [ ]
, extraAcpi       ? [ ]
, drivers         ? osxKvm.opencore.defaultDrivers
, plistOverrides  ? { }
, runtimeDir      ? "/home/stefan/Documents/OSX-KVM"    # holds mac_hdd_ng.img + BaseSystem.img
, videos          ? [ { model.type = "vmvga"; } ]
, darwinKvmStyle  ? false                               # Match DarwinKVM's reference XML; CPU model and <loader>/<nvram> stay OSX-KVM.
}:

let
  ocImage = osxKvm.mkImage {
    inherit profile extraKexts extraKextBlocks extraAcpi drivers plistOverrides;
  };

  optionalAttrs = c: a: if c then a else {};
  optionals     = c: l: if c then l else [];

  darwinKvmDomainExtras = optionalAttrs darwinKvmStyle {
    memoryBacking.nosharepages = {};
  };

  # Not firmware='efi': that autoselects stock OVMF over OSX-KVM's patched build, which won't boot.
  darwinKvmOsExtras = optionalAttrs darwinKvmStyle {
    bootmenu.enable = true;
  };

  clockTimers =
    if darwinKvmStyle then [
      { name = "rtc";  tickpolicy = "catchup"; }
      { name = "pit";  tickpolicy = "delay"; }
      { name = "hpet"; present = true; }
      { name = "tsc";  present = true; mode = "native"; }
    ] else [
      { name = "hpet"; present = false; }
      { name = "tsc";  present = true; mode = "native"; }
    ];

  featuresSection =
    { acpi = { }; apic = { }; }
    // optionalAttrs (!darwinKvmStyle) { vmport = { state = false; }; };

  crashAction = if darwinKvmStyle then "restart" else "destroy";

  darwinKvmDeviceExtras = optionalAttrs darwinKvmStyle {
    watchdog = { model = "itco"; action = "none"; };
  };

  # QEMU 6.1+ needs ACPI PCI hotplug-with-bridge-support off for the OpenCore macOS path.
  darwinKvmQemuPrefix = optionals darwinKvmStyle [
    { value = "-global"; }
    { value = "ICH9-LPC.acpi-pci-hotplug-with-bridge-support=off"; }
  ];

  hasPin = pin != null;
  hasGpu = hostdevs != [];

  vcpuCount =
    if hasPin
    then builtins.length pin.vmCores
    else topology.sockets * topology.cores * topology.threads;

  cputuneSection = optionalAttrs hasPin {
    cputune = {
      emulatorpin.cpuset = pin.hostCores;
      vcpupin = builtins.genList (i: {
        vcpu = i;
        cpuset = toString (builtins.elemAt pin.vmCores i);
      }) (builtins.length pin.vmCores);
    };
  };

  # AMDRadeonX6000/AGPM expect the GPU at slot 1 multifunction (the MacPro7,1 path); other slots
  # hide it. No explicit <alias>, so spoofGpu.aliasIdx keys off the auto "hostdevN".
  gpuControllers = optionals hasGpu [{
    type = "pci"; index = 1; model = "pcie-root-port";
    address = { type = "pci"; domain = 0; bus = 0; slot = 1; function = 0; };
  }];

  mkHostdev = i: h:
    let isFirst = i == 0;
        isMulti = builtins.length hostdevs > 1;
    in {
      mode = "subsystem"; type = "pci"; managed = true;
      source.address = { domain = 0; inherit (h) bus slot function; };
      address = {
        type = "pci"; domain = 0; bus = 1; slot = 0; function = i;
      } // optionalAttrs (isFirst && isMulti) {
        multifunction = true;
      };
    } // optionalAttrs (h ? rom) {
      rom.file = h.rom;
    };

  mkEvdev = e:
    {
      type = "evdev";
      source =
        { inherit (e) dev; }
        // optionalAttrs (e ? grab)       { inherit (e) grab; }
        // optionalAttrs (e ? grabToggle) { inherit (e) grabToggle; }
        // optionalAttrs (e ? repeat)     { inherit (e) repeat; };
    };

  baseQemuArgs = [
    # OSX-KVM's OpenCore.qcow2 expects isa-applesmc, not VirtualSMC.kext.
    { value = "-device"; }
    { value = "isa-applesmc,osk=ourhardworkbythesewordsguardedpleasedontsteal(c)AppleComputerInc"; }
    { value = "-smbios"; }
    { value = "type=2"; }
    # Overrides libvirt's -cpu (last wins) for +invtsc/vmware-cpuid-freq. Installed macOS panics on Penryn.
    { value = "-cpu"; }
    { value = "Skylake-Client,-hle,-rtm,kvm=on,vendor=GenuineIntel,+invtsc,vmware-cpuid-freq=on"; }
  ];

  # 64 GiB MMIO64 window, else OVMF can't map Navi 21's resizable BAR and macOS never sees the GPU.
  mmio64Args = optionals hasGpu [
    { value = "-fw_cfg"; }
    { value = "name=opt/ovmf/X-PciMmio64Mb,string=65536"; }
  ];

  # slirp hostfwd takes no ranges.
  expandRange = f:
    let to = if f ? to then f.to else f.from;
    in builtins.genList (i: {
      inherit (f) proto;
      port = f.from + i;
      guestPort = (f.guest or f.from) + i;
      host = f.host or "";
    }) (to - f.from + 1);
  hostfwdEntries = builtins.concatLists (map expandRange portForwards);
  hostfwdStr = builtins.concatStringsSep ","
    (map (e: "hostfwd=${e.proto}:${e.host}:${toString e.port}-:${toString e.guestPort}") hostfwdEntries);
  netArgs = optionals (portForwards != []) [
    { value = "-netdev"; }
    { value = "user,id=osxnet0,${hostfwdStr}"; }
    { value = "-device"; }
    { value = "virtio-net-pci,netdev=osxnet0,mac=${macAddress},bus=pcie.0,addr=0x6"; }
  ];

  # <qemu:override> because -set fails against libvirt's JSON -device emission.
  spoofOverride = optionalAttrs (spoofGpu != null) {
    qemu-override.device = {
      alias = "hostdev${toString spoofGpu.aliasIdx}";
      frontend.property = [
        { name = "x-pci-device-id"; type = "unsigned"; value = toString spoofGpu.deviceId; }
      ];
    };
  };

  domain =
{
  type = "kvm";
  inherit name uuid;

  memory        = { unit = "MiB"; count = memory; };
  currentMemory = { unit = "MiB"; count = currentMemory; };

  vcpu = { placement = "static"; count = vcpuCount; };

  os = {
    type    = "hvm";
    arch    = "x86_64";
    machine = "q35";
    loader = {
      readonly = true;
      type     = "pflash";
      path     = "${osxKvm.ovmf.code}";
    };
    nvram = {
      template = "${osxKvm.ovmf.varsTemplate}";
      path     = "/var/lib/libvirt/qemu/nvram/${name}_VARS.fd";
    };
  } // darwinKvmOsExtras;

  features = featuresSection;

  cpu = {
    mode  = "custom";
    match = "exact";
    check = "none";
    model = { fallback = "allow"; name = "Skylake-Client"; };
    inherit topology;
  };

  clock = {
    offset = "utc";
    timer = clockTimers;
  };

  on_poweroff = "destroy";
  on_reboot   = "restart";
  on_crash    = crashAction;

  devices = {
    emulator = "${pkgs.qemu_kvm}/bin/qemu-system-x86_64";

    disk = [
      # libvirt rejects readonly on SATA and store paths are RO; macOS ignores the bus after UEFI handoff.
      {
        type = "file"; device = "disk";
        driver.name = "qemu"; driver.type = "qcow2";
        source.file = "${ocImage}";
        target = { dev = "vda"; bus = "virtio"; };
        readonly = {};
        boot.order = 1;
      }
      {
        type = "file"; device = "disk";
        driver.name = "qemu"; driver.type = "raw";
        source.file = "${runtimeDir}/BaseSystem.img";
        target = { dev = "sdb"; bus = "sata"; };
      }
      {
        type = "file"; device = "disk";
        driver.name = "qemu"; driver.type = "qcow2";
        source.file = "${runtimeDir}/mac_hdd_ng.img";
        target = { dev = "sdc"; bus = "sata"; };
      }
    ];

    controller = [
      # On pcie.0 so libvirt doesn't auto-create a pcie-pci-bridge for it.
      {
        type = "usb"; index = 0; model = "qemu-xhci";
        address = { type = "pci"; domain = 0; bus = 0; slot = 5; function = 0; };
      }
      { type = "sata"; index = 0; }
      { type = "pci";  index = 0; model = "pcie-root"; }
    ] ++ gpuControllers;

    # virtio because macOS recovery lacks e1000e. With portForwards it moves to qemu-commandline,
    # since nixvirt's <interface> can't express hostfwd.
    interface = optionals (portForwards == []) [{
      type        = "user";
      mac.address = macAddress;
      model.type  = "virtio";
      link.state  = "up";
      address = { type = "pci"; domain = 0; bus = 0; slot = 6; function = 0; };
    }];

    input = [
      { type = "keyboard"; bus = "usb"; }
      { type = "tablet";   bus = "usb"; }
    ] ++ (map mkEvdev evdev);

    memballoon =
      if balloon then {
        model = "virtio"; autodeflate = true; freePageReporting = true;
        address = { type = "pci"; domain = 0; bus = 0; slot = 7; function = 0; };
      } else { model = "none"; };
    video = videos;
  }
  // optionalAttrs sound {
    sound = { model = "ich9"; audio.id = 1; };
    audio = { id = 1; type = "pipewire"; runtimeDir = "/run/user/1000"; };
  }
  # vmvga keeps SPICE so OpenCore is visible before the GPU kexts load; model.type "none" drops both.
  // optionalAttrs (builtins.any (v: v.model.type or "" != "none") videos) {
    graphics = {
      type = "spice"; autoport = true;
      listen = { type = "address"; address = "127.0.0.1"; };
    };
  } // optionalAttrs hasGpu {
    hostdev = builtins.genList
      (i: mkHostdev i (builtins.elemAt hostdevs i))
      (builtins.length hostdevs);
  } // darwinKvmDeviceExtras;

  qemu-commandline.arg = darwinKvmQemuPrefix ++ baseQemuArgs ++ mmio64Args ++ netArgs;
}
// cputuneSection
// spoofOverride
// darwinKvmDomainExtras;
in
{
  inherit domain;
  configPlist = ocImage.plist;
}
