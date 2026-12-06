# source = "darwinOCPkg" is royalgraphx's repackaging; missing files fall through to OpenCorePkg + OcBinaryData.

{ lib, fetchzip, runCommand
, source ? "opencore"
}:

assert lib.elem source [ "opencore" "darwinOCPkg" ];

let
  # darwinOCPkg's ocVersion must match its `version` file ("Derived from OpenCorePkg X.Y.Z"); bump with darwinOcRev.
  pinned = {
    opencore = {
      ocVersion       = "1.0.7";
      ocReleaseSha256 = "1jhi8nnab2rvg8pyawn9cxg8j867422xk1xmvzzfb09yn71gxfm8";
    };
    darwinOCPkg = {
      ocVersion       = "1.0.4";
      ocReleaseSha256 = "sha256-B01OlZzEMmpXDguyvADxH5GWjZzFJUKF/QVuHFgQ1CQ=";
    };
  }.${source};

  inherit (pinned) ocVersion;

  ocRelease = fetchzip {
    url = "https://github.com/acidanthera/OpenCorePkg/releases/download/${ocVersion}/OpenCore-${ocVersion}-RELEASE.zip";
    sha256 = pinned.ocReleaseSha256;
    stripRoot = false;
  };

  # OpenCanopy assets + HfsPlus.efi, which the release zip lacks.
  ocBinaryData = fetchzip {
    url = "https://github.com/acidanthera/OcBinaryData/archive/e74e533d8f89c1d5014cfb47c185502bf415741f.tar.gz";
    sha256 = "1dj3mzcbch8m6h88w872bp5anjv95sdz7x8fpcax1n8qkl381407";
  };

  darwinOcRev = "82a28361b61d4f664fb6e4f34789abce22bc3088";  # main @ 2025-06-03
  darwinOcRelease = fetchzip {
    url = "https://github.com/royalgraphx/DarwinOCPkg/archive/${darwinOcRev}.tar.gz";
    sha256 = "sha256-95xaDYtNFytic57oe6Y80B1GOkG2vG7MkiyVAbu5Erg=";
  };

  # e.g. AudioDxe.efi isn't in DarwinOCPkg's Drivers/.
  primaryEfi  = if source == "darwinOCPkg"
                then "${darwinOcRelease}/X64/EFI"
                else "${ocRelease}/X64/EFI";
  fallbackEfi = "${ocRelease}/X64/EFI";

  defaultDrivers = [
    "OpenRuntime.efi"
    "OpenCanopy.efi"
    "OpenHfsPlus.efi"
    "AudioDxe.efi"
    "ResetNvramEntry.efi"
  ];

  mkEfi = { drivers ? defaultDrivers }:
    runCommand "opencore-efi-base-${source}-${ocVersion}" { } ''
      mkdir -p $out/BOOT $out/OC/{Drivers,Tools,Kexts,ACPI,Resources}

      for f in BOOT/BOOTx64.efi OC/OpenCore.efi; do
        if   [ -e "${primaryEfi}/$f"  ]; then cp "${primaryEfi}/$f"  "$out/$f"
        elif [ -e "${fallbackEfi}/$f" ]; then cp "${fallbackEfi}/$f" "$out/$f"
        else echo "opencore-base: '$f' not in primary or fallback EFI tree" >&2; exit 1
        fi
      done

      # An unresolved driver fails the build rather than at boot.
      ${lib.concatMapStringsSep "\n" (d: ''
        if   [ -e "${primaryEfi}/OC/Drivers/${d}" ]; then
          cp "${primaryEfi}/OC/Drivers/${d}" $out/OC/Drivers/
        elif [ -e "${fallbackEfi}/OC/Drivers/${d}" ]; then
          cp "${fallbackEfi}/OC/Drivers/${d}" $out/OC/Drivers/
        elif [ -e "${ocBinaryData}/Drivers/${d}" ]; then
          cp "${ocBinaryData}/Drivers/${d}" $out/OC/Drivers/
        else
          echo "opencore-base: driver '${d}' not in DarwinOCPkg/OpenCorePkg/OcBinaryData" >&2
          exit 1
        fi
      '') drivers}

      # DarwinOCPkg ships only .gitkeep in Tools/ and Resources/.
      cp ${ocRelease}/X64/EFI/OC/Tools/OpenShell.efi   $out/OC/Tools/Shell.efi
      cp ${ocRelease}/X64/EFI/OC/Tools/ResetSystem.efi $out/OC/Tools/
      cp -r ${ocBinaryData}/Resources/. $out/OC/Resources/
    '';

  # Static ELF, no patchelf needed.
  ocvalidate = runCommand "ocvalidate-${ocVersion}" { } ''
    install -Dm755 ${ocRelease}/Utilities/ocvalidate/ocvalidate.linux \
      $out/bin/ocvalidate
  '';

  # DarwinOCPkg's Sample.plist is QEMU-targeted.
  samplePlist =
    if source == "darwinOCPkg"
    then "${darwinOcRelease}/Docs/Sample.plist"
    else "${ocRelease}/Docs/Sample.plist";
in
{
  inherit ocVersion mkEfi defaultDrivers ocvalidate samplePlist;
  efi = mkEfi { };
}
