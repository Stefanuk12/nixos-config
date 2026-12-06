# OpenCore settings both macOS VMs need on KVM; Sample.plist's defaults are for bare metal.
{
  booterQuirks = {
    EnableWriteUnprotector = false;
    RebuildAppleMemoryMap = true;
    SetupVirtualMap = false;
    SyncRuntimePermissions = true;
  };

  # npci=0x3000 plus this get past PCI enumeration on KVM.
  iopciHotplugPatch = {
    Arch = "x86_64";
    Base = "__ZN17IOPCIConfigurator18IOPCIIsHotplugPortEP16IOPCIConfigEntry";
    Comment = "CaseySJ | IOPCIIsHotplugPort | Fix PCI bus enumeration on KVM | 13.0+";
    Count = 1;
    Enabled = true;
    Find = { _type = "data"; value = "RYQAdUs="; };
    Identifier = "com.apple.iokit.IOPCIFamily";
    Limit = 0;
    Mask = { _type = "data"; value = "//8A//8="; };
    MaxKernel = "25.99.99";
    MinKernel = "22.0.0";
    Replace = { _type = "data"; value = "AAAA6wA="; };
    ReplaceMask = { _type = "data"; value = "AAAA/wA="; };
    Skip = 0;
  };
}
