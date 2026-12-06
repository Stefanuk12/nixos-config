args@{ pkgs, osxKvm, ... }:

let
  # No passthrough: macOS has no RTX 5080 driver. With a supported AMD card, re-add `hostdevs`
  # (bus = hw.dgpu.busInt, functions 0 and 1, fresh VBIOS), `spoofGpu`, and
  # `videos = [ { model.type = "none"; } ]`.

  # overrideScope shadows the function-arg osxKvm.
  osxKvm = args.osxKvm.overrideScope (final: prev: {
    opencore = prev.opencore.override { source = "darwinOCPkg"; };
  });

  # mkImage wants `drivers` as a sibling arg, not in the profile.
  inherit (profile) drivers;

  ssdtEcUsbx = pkgs.fetchurl {
    url = "https://github.com/royalgraphx/DarwinOCPkg/raw/refs/heads/main/Docs/AcpiSamples/SSDT-EC-USBX.aml";
    sha256 = "1a5lywmg7i64ygy3d6hsliyg1hbd53akm88sva8faqidhhv9xh21";
  };
  ssdtPlug = pkgs.fetchurl {
    url = "https://github.com/royalgraphx/DarwinOCPkg/raw/refs/heads/main/Docs/AcpiSamples/SSDT-PLUG.aml";
    sha256 = "1703gw6hkwbb4ll8cj9dcbvxlpn5x11qhfxcgsdgljfb51lkb96z";
  };

  vmHideSrc = pkgs.fetchzip {
    url = "https://github.com/Carnations-Botanica/VMHide/releases/download/2.0.0/VMHide-2.0.0-RELEASE.zip";
    sha256 = "199qmmkpcgswdb9pdvw55n2kvzvhprzq0qj78i0sn40yvy631ppz";
    stripRoot = false;
  };
  vmHide = pkgs.runCommand "VMHide-2.0.0" { } ''
    cp -r ${vmHideSrc}/VMHide.kext $out
  '';

  ocKvm = import ../lib/oc-kvm-fixes.nix;

  profile = osxKvm.profiles.mp71 // {
    kexts = osxKvm.profiles.mp71.kexts ++ [
      {
        name = "VMHide.kext";
        bundle = vmHide;
        bundlePath = "VMHide.kext";
        executablePath = "Contents/MacOS/VMHide";
        minKernel = "19.0.0";
        comment = "Mask hypervisor CPUID/SMBIOS/ioreg from anti-VM heuristics";
      }
    ];

    acpi = [
      {
        name = "SSDT-EC-USBX.aml";
        source = ssdtEcUsbx;
        comment = "Fake USB-only EC + USBX power properties";
      }
      {
        name = "SSDT-PLUG.aml";
        source = ssdtPlug;
        comment = "X86PlatformPlugin (XCPM) CPU power management";
      }
    ];

    drivers = [
      "OpenRuntime.efi"
      "OpenPartitionDxe.efi"
      "HfsPlus.efi"
      "ResetNvramEntry.efi"
    ];
  };

  plistOverrides = {
    Booter.Quirks = ocKvm.booterQuirks;

    Kernel = {
      Patch = [ ocKvm.iopciHotplugPatch ];
      Quirks = {
        ForceSecureBootScheme = true; # x86 SB matches Apple's verifier
        PanicNoKextDump = true;
        PowerTimeoutKernelPanic = true;
        ProvideCurrentCpuInfo = true; # avoid hypervisor-mismatch panic
      };
      Emulate.MaxKernel = "29.99.99";
      Scheme = {
        CustomKernel = false;
        FuzzyMatch = false;
        KernelArch = "x86_64";
        KernelCache = "Auto";
      };
    };

    Misc = {
      Boot.PollAppleHotKeys = true;
      Debug = {
        AppleDebug = true;
        ApplePanic = true;
        DisableWatchDog = true;
        Target = 51;
      };
      Security = {
        AllowSetDefault = true;
        ExposeSensitiveData = 15;
        ScanPolicy = 0;
        Vault = "Optional";
      };
    };

    UEFI.APFS = {
      MinDate = -1;
      MinVersion = -1;
    };
  };

  # Exported so domains.nix's governor hook can read it.
  pin = import ../lib/pinning.nix;

  vm = (import ../lib/mkMacOSVM.nix { inherit pkgs osxKvm; }) {
    inherit profile plistOverrides drivers;
    name = "osx-kvm-gpu";
    uuid = "9a8f7c3e-2d4b-4a1c-9e6f-5b0c1d2e3f4b";
    darwinKvmStyle = true;
    memory = 16384;
    topology = {
      sockets = 1;
      cores = 6;
      threads = 2;
    };
    inherit pin;
    portForwards = [
      {
        proto = "tcp";
        from = 47984;
      } # Sunshine HTTPS (pairing)
      {
        proto = "tcp";
        from = 47989;
        to = 47990;
      } # Sunshine HTTP UI + redirect
      {
        proto = "tcp";
        from = 48010;
      } # Sunshine RTSP
      {
        proto = "udp";
        from = 47998;
        to = 48000;
      } # Sunshine video / control / audio
      {
        proto = "tcp";
        from = 1714;
        to = 1715;
      } # KDE Connect data (low half)
      {
        proto = "tcp";
        from = 1717;
        to = 1764;
      } # KDE Connect data (high half; skip 1716)
    ];
  };
in
{
  inherit (vm) domain configPlist;
  inherit pin;

  governor = {
    enable = true;
    active = "performance";
    restore = "schedutil";
  };
}
