{
  inputs,
  pkgs,
  config,
  lib,
  ...
}:

let
  mkWindowsVM = import ./lib/mkWindowsVM.nix;

  vms = {
    win11-base   = import ./vms/win11-base.nix     { inherit config pkgs; };
    win11-rblx   = import ./vms/win11-rblx.nix     { inherit config pkgs; };
    win11-rblx-2 = import ./vms/win11-rblx-2.nix   { inherit config pkgs; };
    win11-rust   = import ./vms/win11-rust.nix     { inherit config pkgs; };
    win11-office = import ./vms/win11-office.nix   { inherit pkgs; };
    gaming       = import ./vms/gaming.nix         { inherit config pkgs; };
  };

  # Each exports { domain, configPlist, pin?, governor?, active? }.
  osxKvm = inputs.osx-kvm.lib.mkOsxKvm { inherit pkgs; };
  osxModules = {
    osx-kvm      = import ./vms/osx-kvm.nix      { inherit pkgs osxKvm; };
    osx-kvm-gpu  = import ./vms/osx-kvm-gpu.nix  { inherit pkgs osxKvm; };
    osx-imessage = import ./vms/osx-imessage.nix { inherit inputs pkgs osxKvm; };
  };

  mkDomain = domain: active: {
    definition = inputs.nixvirt.lib.domain.writeXML domain;
    inherit active;
  };

  mkCase = { name, active, restore, vmCores, hostCores }: ''
    ${name})
      case "$OPERATION/$SUB_OPERATION" in
        prepare/begin)
          set_governor "${vmCores}" "${active}"
          set_governor "${hostCores}" "${active}"
          ;;
        release/end)
          set_governor "${vmCores}" "${restore}"
          set_governor "${hostCores}" "${restore}"
          ;;
      esac
      ;;
  '';

  windowsCases =
    let withGov = lib.filterAttrs
          (_: cfg: (cfg.governor or {}).enable or false) vms;
    in lib.mapAttrsToList (_: cfg: mkCase {
      inherit (cfg) name;
      active    = cfg.governor.active  or "performance";
      restore   = cfg.governor.restore or "schedutil";
      vmCores   = lib.concatMapStringsSep "," toString (cfg.cpu.pinTo or []);
      hostCores = cfg.cpu.hostCores or "";
    }) withGov;

  osxCases =
    let withGov = lib.filterAttrs
          (_: m: ((m.governor or {}).enable or false) && (m ? pin)) osxModules;
    in lib.mapAttrsToList (_: m: mkCase {
      name      = m.domain.name;
      active    = m.governor.active  or "performance";
      restore   = m.governor.restore or "schedutil";
      vmCores   = lib.concatMapStringsSep "," toString m.pin.vmCores;
      hostCores = m.pin.hostCores;
    }) withGov;

  allCases = windowsCases ++ osxCases;

  governorHook = pkgs.writeShellScript "qemu-governor" ''
    GUEST_NAME="$1"
    OPERATION="$2"
    SUB_OPERATION="$3"

    set_governor() {
      local cores="$1"
      local governor="$2"
      for core in ''${cores//,/ }; do
        echo "$governor" > /sys/devices/system/cpu/cpu''${core}/cpufreq/scaling_governor 2>/dev/null || true
      done
    }

    case "$GUEST_NAME" in
      ${builtins.concatStringsSep "\n      " allCases}
    esac
  '';

  hasHooks = allCases != [];

  pinning = import ./lib/pinning.nix;
  pinnedNames =
    lib.mapAttrsToList (_: cfg: cfg.name) (lib.filterAttrs (_: cfg: (cfg.cpu.pinTo or [ ]) != [ ]) vms)
    ++ map (m: m.domain.name) (lib.filter (m: m ? pin) (builtins.attrValues osxModules));

  cpuIsolateHook = lib.getExe (pkgs.writeShellApplication {
    name = "qemu-cpu-isolate";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      object=$1
      command=$2

      case "$object" in
        ${lib.concatStringsSep "|" pinnedNames}) ;;
        *) exit 0 ;;
      esac

      for unit in system.slice user.slice init.scope; do
        case "$command" in
          started) systemctl set-property --runtime -- "$unit" AllowedCPUs=${pinning.hostCores} ;;
          release) systemctl set-property --runtime -- "$unit" AllowedCPUs=${pinning.allCores} ;;
        esac
      done
    '';
  });

  vmsWithHugepages = lib.filterAttrs (_: cfg:
    let hp = cfg.hugepages or false;
    in if builtins.isAttrs hp then hp.enable or false else hp
  ) vms;

  memToMB = cfg:
    let u = cfg.memoryUnit or "G";
    in if u == "G" then cfg.memory * 1024 else cfg.memory;

  pageSizeKB = cfg:
    let
      hp = cfg.hugepages;
      sz = if builtins.isAttrs hp then hp.size or null else null;
      u  = if builtins.isAttrs hp then hp.unit or "G" else "G";
    in
      if sz == null then 2048
      else if u == "G" then sz * 1048576
      else if u == "M" then sz * 1024
      else sz;

  totalPagesBySize = builtins.foldl' (acc: cfg:
    let
      psk = pageSizeKB cfg;
      memKB = memToMB cfg * 1024;
      pages = memKB / psk;
      prev = acc.${toString psk} or 0;
    in acc // { ${toString psk} = prev + pages; }
  ) {} (builtins.attrValues vmsWithHugepages);

  needs2M = totalPagesBySize ? "2048";

  # The kernel ignores nr_overcommit_hugepages for gigantic pages, so the pool would silently stay empty.
  gianticSizes = builtins.filter (s: s != "2048") (builtins.attrNames totalPagesBySize);
in
{
  imports = [
    inputs.nixvirt.nixosModules.default
  ];

  virtualisation.libvirt.enable = true;
  virtualisation.libvirt.connections."qemu:///system".domains =
    (lib.mapAttrsToList (_: cfg: mkDomain (mkWindowsVM cfg) false) vms)
    ++ map (m: mkDomain m.domain (m.active or false)) (builtins.attrValues osxModules);

  # For inspecting the post-ocvalidate config.plist.
  environment.etc = lib.mapAttrs'
    (n: m: lib.nameValuePair "osx-kvm/${n}/config.plist" { source = m.configPlist; })
    osxModules;

  virtualisation.libvirtd.hooks.qemu = {
    cpu-isolate = cpuIsolateHook;
    governor = lib.mkIf hasHooks governorHook;
  };

  # Leftover symlink from when the governor hook was installed by hand; remove once gone.
  systemd.tmpfiles.rules = [ "r /var/lib/libvirt/hooks/qemu" ];

  # +1 GB headroom for other consumers (e.g. postgres).
  boot.kernel.sysctl = lib.mkIf needs2M {
    "vm.nr_overcommit_hugepages" = totalPagesBySize."2048" + 512;
  };

  assertions = map (sz: {
    assertion = false;
    message = ''
      A VM requests ${sz}kB hugepages, but only 2MB pages are set up here (they are the
      only size the kernel will hand out on demand). Either switch that VM to
      `hugepages = { enable = true; size = 2; unit = "M"; }`, or reserve the gigantic
      pages at boot with kernel params (hugepagesz=${sz}kB hugepages=N) — note that
      permanently reserves the RAM whether or not the VM is running.
    '';
  }) gianticSizes;
}
