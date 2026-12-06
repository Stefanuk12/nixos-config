# Plist-only kext (RehabMan, GPLv2), generated inline to avoid depending on third-party hosts. Its
# personalities out-match AppleIntelMCEReporter, which panics on MacPro7,1 with non-ECC guest RAM.

{ lib, writeText, runCommand }:

let
  mcePersonality = category: {
    CFBundleIdentifier = "com.apple.driver.AppleIntelMCEReporter";
    IOClass = "IOService";
    IOMatchCategory = category;
    IOProbeScore = 5000;
  };

  infoPlist = writeText "Info.plist" (lib.generators.toPlist { escape = true; } {
    CFBundleDevelopmentRegion = "English";
    CFBundleGetInfoString = "AppleMCEReporterDisabler 0.5";
    CFBundleIdentifier = "org.rehabman.disabler.MCEReporter";
    CFBundleInfoDictionaryVersion = "6.0";
    CFBundleName = "AppleMCEReporterDisabler";
    CFBundlePackageType = "KEXT";
    CFBundleVersion = "0.5";
    IOKitPersonalities = {
      MCEInterruptControllerDisabler = mcePersonality "AppleIntelMCEInterruptController" // {
        IOPropertyMatch = map (id: { board-id = id; }) [
          "Mac-F60DEB81FF30ACF6"
          "Mac-7BA5B2D9E42DDD94"
          "Mac-27AD2F918AE68F61"
        ];
        IOProviderClass = "IOPlatformExpertDevice";
      };
      MCEReporterDisabler = mcePersonality "AppleIntelMCEReporter" // {
        IOProviderClass = "AppleIntelMCEInterruptNub";
      };
    };
  });
in
runCommand "AppleMCEReporterDisabler-0.5" { } ''
  mkdir -p $out/Contents
  cp ${infoPlist} $out/Contents/Info.plist
''
