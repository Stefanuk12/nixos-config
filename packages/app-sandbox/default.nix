# Generic bubblewrap "clean machine" sandbox builder. Wraps an app in a buildFHSEnv + bwrap jail
# that spoofs the obvious host-identifying surfaces (passwd/group, machine-id, DMI/SMBIOS, hostname,
# timezone/locale/fonts, audio device names via a nested PipeWire) and shapes /dev, /sys, /run, /etc
# so NIC MACs, disk serials, monitor EDID and the real username never reach the app. Everything
# app-specific (installer, extra modes, keyring/user-systemd bootstrap, flatpak) is an argument;
# Noxira is just one instantiation (see system/home/app/other/noxira-sandbox.nix).
#
# Hard HWID ceiling, unchanged by any of this: shared host kernel + GPU driver (no VM), no outer
# seccomp, and GPU UUID/model, CPU model/microcode, RAM and kernel version stay real.
{ lib, pkgs }:

{
  # Identity / naming.
  appName ? "app",                       # derivation + service + command prefix
  storePrefix ? "rt",                     # nix store derivation prefix (innocuous, no app identity)
  displayName ? appName,                 # systemd unit Description
  user,                                  # real host user the service runs as
  uid ? 1000,
  ns ? appName,                          # PIA netns + bridge name
  hostname ? "localhost",                # UTS hostname the app sees
  waylandDisplay ? "wayland-1",          # socket name the app sees inside, at $XDG_RUNTIME_DIR
  waylandHostSocket ? null,              # host socket to expose as that; null = the real one
  innerUser ? "player",                  # persona username the app sees
  sandboxHome ? "/home/${user}/.local/share/${appName}-sandbox",
  flatpakDir ? null,                     # host flatpak installation to share in; null = the user's

  # Persona / spoof values.
  machineId ? "f7c6d0d3ada1e9e2d40477e7a3423224",
  dmi ? { },                             # merged over dmiDefaults below
  timezone ? "Europe/London",
  locale ? "en_GB.UTF-8",
  fontPkgs ? (p: with p; [ dejavu_fonts liberation_ttf noto-fonts-color-emoji ]),

  # GPU exposure.
  gpu ? "0000:01:00.0",                  # PCI address whose sysfs dir is bound for enumeration
  driNodes ? [ "card0" "renderD129" ],   # /dev/dri nodes to bind (names, not the whole dir)

  # Audio: a nested PipeWire presents generic sink/source names and tunnels to the host pulse.
  audio ? { },                           # merged over audioDefaults below

  # Behaviour toggles.
  needsFlatpak ? true,                   # patched flatpak (adds /sys/firmware/dmi to its allowlist)
  needsKeyring ? true,                   # gnome-keyring + libsecret in the env
  needsUserSystemd ? true,               # systemd + slirp4netns for an in-sandbox `systemd --user`
  needsBrowser ? true,                   # chromium for account sign-in
  confineVpn ? true,                     # run the service inside the PIA netns
  # User-namespace isolation: CAP_SYS_PTRACE scoped to only the sandbox (lets process_vm_readv
  # work between sandbox processes despite ptrace_scope=1, without weakening the host).
  unshareUser ? false,

  # App hooks.
  installer ? null,                      # store path run on first launch, or null
  modes ? [ "app" "check" ],             # launcher-accepted modes (usage string + arg guard)
  extraTargetPkgs ? (_p: [ ]),           # appended to the FHS env package set
  extraEnvArgs ? [ ],                    # extra bwrap --setenv args (single-line strings)
  extraBwrapArgs ? [ ],                  # appended after all built-in binds (later binds win)
  extraCapabilities ? [ ],               # Linux caps the service keeps and bwrap carries into the sandbox
  # The in-sandbox entry script. Default carries the Noxira modes/keyring/user-systemd logic;
  # override wholesale for a different app. Receives the resolved helper paths via `ctx`.
  mkEntry ? null,

  pia ? { },                             # merged over piaDefaults below
}:

let
  homeDir = "/home/${user}";
  # The flatpak install shared into the sandbox. Off /home/<user> by default so the engine's own
  # /proc/self/mountinfo (readable despite the non-dumpable flag) does not leak the real username in
  # every flatpak bind's source path; a dedicated install also keeps the host's other flatpaks out.
  flatpakSrc = if flatpakDir != null then flatpakDir else "${homeDir}/.local/share/flatpak";
  innerHome = "/home/${innerUser}";
  runtimeDir = "/run/user/${toString uid}";
  waylandSrc = if waylandHostSocket != null then waylandHostSocket else "${runtimeDir}/${waylandDisplay}";

  dmiDefaults = {
    biosVendor = "American Megatrends International, LLC.";
    biosVersion = "3.20";
    biosDate = "08/14/2025";
    biosRelease = "5.35";
    sysVendor = "ASRock";
    productName = "To Be Filled By O.E.M.";
    productVersion = "To Be Filled By O.E.M.";
    productSerial = "EA6FA0CA9419";
    productSku = "To Be Filled By O.E.M.";
    productUuid = "2222bc49-7aef-4373-9f32-17da27cdab84";
    productFamily = "To Be Filled By O.E.M.";
    boardVendor = "ASRock";
    boardName = "B650M Pro RS";
    boardVersion = "";
    boardSerial = "FD23A6026B7A41";
    boardAssetTag = "";
    chassisVendor = "ASRock";
    chassisVersion = "";
    chassisSerial = "To Be Filled By O.E.M.";
    chassisAssetTag = "";
    chassisType = "3";
    modalias = "dmi:bvnAmericanMegatrendsInternational,LLC.:bvr3.20:bd08/14/2025:br5.35:svnASRock:pnToBeFilledByO.E.M.:pvrToBeFilledByO.E.M.:skuToBeFilledByO.E.M.:rvnASRock:rnB650MProRS:rvr:cvnASRock:ct3:cvr:";
  };
  d = dmiDefaults // dmi;

  audioDefaults = {
    enable = true;
    sinkNode = "alsa_output.pci-0000_00_1f.3.analog-stereo";
    sinkDesc = "Built-in Audio Analog Stereo";
    sourceNode = "alsa_input.pci-0000_00_1f.3.analog-stereo";
    sourceDesc = "Built-in Audio Analog Stereo";
  };
  a = audioDefaults // audio;

  piaDefaults = {
    region = "uk";
    namespaceAddress = "192.168.30.2";
    bridgeAddress = "192.168.30.1";
    namespaceAddressIPv6 = "fd93:9701:1e::2";
    bridgeAddressIPv6 = "fd93:9701:1e::1";
  };
  p' = piaDefaults // pia;

  command = "${appName}-sandbox";
  serviceName = "${storePrefix}-svc@";

  # /proc/cmdline is kernel-global (not namespaced), so the nested app would otherwise read the real
  # host boot line — which leaks strong tells (the NixOS init= store path, iommu/vfio-pci GPU
  # passthrough, video= monitor, lsm list). Replace it with a generic one. flatpak mounts a fresh
  # /proc inside its own bwrap, so the override has to be bound there (see flatpakPatched), not here.
  scrubbedCmdline = pkgs.writeText "${storePrefix}-cmdline"
    "BOOT_IMAGE=/boot/vmlinuz-linux root=UUID=a1b2c3d4-0000-4000-8000-000000000000 rw quiet loglevel=3\n";

  flatpakPatched = pkgs.flatpak.overrideAttrs (old: {
    # Flatpak's bubblewrap shares a fixed /sys allowlist (block, bus, class, dev, devices — see
    # sysfs_dirs in common/flatpak-run.c) and never /sys/firmware, so the nested app can't see our
    # fake DMI tables. Add /sys/firmware/dmi to that allowlist. Scoped to this FHS env only.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace common/flatpak-run.c \
        --replace-fail '  "/sys/devices"
};' '  "/sys/devices",
  "/sys/firmware/dmi"
};'
      # Bind a scrubbed /proc/cmdline over flatpak's fresh proc mount (the one the app sees), so the
      # host boot line never reaches the nested app. The source store path resolves in the launching
      # (outer sandbox) mount ns, where /nix is bound; the bind lands in flatpak's own proc.
      substituteInPlace common/flatpak-run.c \
        --replace-fail '    flatpak_bwrap_add_args (bwrap,
                            "--proc", "/proc",
                            NULL);' '    flatpak_bwrap_add_args (bwrap,
                            "--proc", "/proc",
                            "--ro-bind", "${scrubbedCmdline}", "/proc/cmdline",
                            NULL);'
    '';
  });

  machineIdFile = pkgs.writeText "${storePrefix}-mid" "${machineId}\n";

  # slirp4netns is IPv4-only; without this, getaddrinfo returns AAAA records first and the
  # game client's curl hits EAFNOSUPPORT (errno 97) on every Roblox API endpoint.
  gaiConf = pkgs.writeText "${storePrefix}-gai" ''
    precedence ::ffff:0:0/96  100
  '';

  # The host nsswitch.conf uses `resolve [!UNAVAIL=return]` which routes DNS through
  # systemd-resolved via D-Bus.  Inside the sandbox that bus peer goes stale after
  # ~180 s and returns errors (not UNAVAIL), so the `dns` fallback never triggers.
  nsswitchConf = pkgs.writeText "${storePrefix}-nsswitch" ''
    passwd:    files systemd
    group:     files [SUCCESS=merge] systemd
    shadow:    files systemd
    hosts:     files myhostname dns
    services:  files
    protocols: files
    rpc:       files
  '';

  # Host /etc/passwd lists every real account; replace it so uid resolves to the persona only.
  fakePasswd = pkgs.writeText "${storePrefix}-pwd" ''
    root:x:0:0:root:/root:/bin/sh
    ${innerUser}:x:${toString uid}:100:${innerUser}:${innerHome}:/bin/sh
    nobody:x:65534:65534:nobody:/var/empty:/bin/sh
  '';

  # Host /etc/group names the real user in its member fields (wheel, libvirtd, …), recovering it
  # despite fakePasswd. Mirror the persona only.
  fakeGroup = pkgs.writeText "${storePrefix}-grp" ''
    root:x:0:
    users:x:100:${innerUser}
    nogroup:x:65534:
  '';

  # Host /etc/hosts maps 127.0.0.2 to the real hostname, recovering it despite the spoofed UTS name.
  # Mirror the persona hostname only.
  fakeHosts = pkgs.writeText "${storePrefix}-hosts" ''
    127.0.0.1 localhost ${hostname}
    ::1 localhost ${hostname}
  '';

  # /sys/class/dmi/id string files. uuid/serial kept 0400 as on real HW (a world-readable value is
  # a "synthesised DMI" tell); the app only needs them to exist.
  dmiId = pkgs.runCommand "${storePrefix}-dmi-id" { } ''
    mkdir $out
    w() { printf '%s\n' "$2" > $out/$1; }
    w bios_vendor "${d.biosVendor}"
    w bios_version "${d.biosVersion}"
    w bios_date "${d.biosDate}"
    w bios_release "${d.biosRelease}"
    w sys_vendor "${d.sysVendor}"
    w product_name "${d.productName}"
    w product_version "${d.productVersion}"
    w product_serial "${d.productSerial}"
    w product_sku "${d.productSku}"
    w product_uuid "${d.productUuid}"
    w product_family "${d.productFamily}"
    w board_vendor "${d.boardVendor}"
    w board_name "${d.boardName}"
    w board_version "${d.boardVersion}"
    w board_serial "${d.boardSerial}"
    w board_asset_tag "${d.boardAssetTag}"
    w chassis_vendor "${d.chassisVendor}"
    w chassis_version "${d.chassisVersion}"
    w chassis_serial "${d.chassisSerial}"
    w chassis_asset_tag "${d.chassisAssetTag}"
    w chassis_type "${d.chassisType}"
    w modalias "${d.modalias}"
    # On real hardware the uuid/serial fields are root-only (0400); a world-readable value is a
    # "synthesised DMI" tell. Match real perms — Sober only needs them to exist, not to be readable
    # by its own uid (it gets EACCES on real machines too).
    chmod 0400 $out/product_uuid $out/product_serial $out/board_serial
  '';

  # Binary SMBIOS tables for /sys/firmware/dmi/tables, consistent with dmiId. Kept 0400 like real HW.
  dmiTables = pkgs.runCommand "${storePrefix}-dmi-tables" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    mkdir $out
    python3 ${pkgs.writeText "gen-smbios.py" ''
import struct, sys, uuid

def table(type_, handle, formatted, strings):
    # formatted: bytes after the 4-byte header (type, length, handle).
    # strings: list of python str; the string-set is each NUL-terminated,
    # then a final NUL (double-NUL terminates the structure). Empty list -> two NULs.
    length = 4 + len(formatted)
    hdr = struct.pack("<BBH", type_, length, handle)
    if strings:
        ss = b"".join(s.encode() + b"\x00" for s in strings) + b"\x00"
    else:
        ss = b"\x00\x00"
    return hdr + formatted + ss

# These mirror /sys/class/dmi/id so a parser sees one consistent fake machine.
SYS_VENDOR   = "${d.sysVendor}"
PRODUCT_NAME = "${d.productName}"
PRODUCT_SER  = "${d.productSerial}"
PRODUCT_UUID = "${d.productUuid}"
BOARD_VENDOR = "${d.boardVendor}"
BOARD_NAME   = "${d.boardName}"
BOARD_SER    = "${d.boardSerial}"
BIOS_VENDOR  = "${d.biosVendor}"
BIOS_VERSION = "${d.biosVersion}"
BIOS_DATE    = "${d.biosDate}"

# Type 0 — BIOS Information
t0 = table(0, 0x0000,
    struct.pack("<BBHBBQBB",
        1,          # vendor str
        2,          # version str
        0xF000,     # bios starting segment
        3,          # release date str
        0,          # rom size (64k units)
        0x0000000000000008,  # characteristics
        0x00, 0x00),         # characteristics ext 1 & 2
    [BIOS_VENDOR, BIOS_VERSION, BIOS_DATE])

# Type 1 — System Information (carries the product UUID)
# SMBIOS stores the UUID with the first three fields little-endian.
u = uuid.UUID(PRODUCT_UUID)
uuid_le = u.bytes_le
t1 = table(1, 0x0001,
    struct.pack("<BBBB", 1, 2, 3, 4)   # manufacturer, product, version, serial strs
    + uuid_le
    + struct.pack("<B", 0x06)          # wake-up type: power switch
    + struct.pack("<BB", 5, 6),        # sku, family strs
    [SYS_VENDOR, PRODUCT_NAME, "1.0", PRODUCT_SER, "SKU", "To Be Filled By O.E.M."])

# Type 2 — Baseboard Information
t2 = table(2, 0x0002,
    struct.pack("<BBBB", 1, 2, 3, 4)   # manufacturer, product, version, serial strs
    + struct.pack("<B", 0)             # asset tag str (none)
    + struct.pack("<B", 0x09)          # feature flags: hosting board
    + struct.pack("<B", 0)             # location in chassis str (none)
    + struct.pack("<H", 0x0003)        # chassis handle
    + struct.pack("<B", 0x0A)          # board type: motherboard
    + struct.pack("<B", 0),            # number of contained object handles
    [BOARD_VENDOR, BOARD_NAME, "1.0", BOARD_SER])

# Type 3 — Chassis Information
t3 = table(3, 0x0003,
    struct.pack("<B", 1)               # manufacturer str
    + struct.pack("<B", 0x03)          # type: desktop
    + struct.pack("<BBB", 2, 0, 0)     # version str, serial str(none), asset tag(none)
    + struct.pack("<BBB", 0x03, 0x03, 0x02)  # boot-up, psu, thermal states
    + struct.pack("<B", 0x03)          # security status
    + struct.pack("<I", 0)             # oem-defined
    + struct.pack("<BBB", 0, 0, 0),    # height, power cords, contained elements count
    [SYS_VENDOR, "1.0"])

# Type 127 — End-of-Table
t127 = table(127, 0x7F00, b"", [])

dmi_blob = t0 + t1 + t2 + t3 + t127

# SMBIOS 3.0 (64-bit) Entry Point — exactly 0x18 (24) bytes
# Fields: anchor(5) + ep_length(1) + checksum(1) + major(1) + minor(1) +
#         docrev(1) + ep_revision(1) + reserved(1) + max_size(4) + addr(8)
ep_base = struct.pack(
    "<5sBBBBBBBIQ",
    b"_SM3_",   # anchor
    0x18,       # entry point length
    0,          # checksum placeholder
    3, 0, 0,    # SMBIOS major, minor, docrev
    1,          # entry point revision
    0,          # reserved
    len(dmi_blob),
    0,          # table address (unused by kernel sysfs reader)
)
assert len(ep_base) == 0x18, f"EP length {len(ep_base)} != 0x18"
chk = (-sum(ep_base)) & 0xFF
ep = ep_base[:6] + bytes([chk]) + ep_base[7:]

with open(sys.argv[1], "wb") as f: f.write(ep)
with open(sys.argv[2], "wb") as f: f.write(dmi_blob)
    '' } $out/smbios_entry_point $out/DMI
    # Real firmware tables are root-only (0400); match that so a readable copy isn't a tell. Sober
    # gets EACCES on these on real machines (it runs as a normal user) and still works.
    chmod 0400 $out/smbios_entry_point $out/DMI
  '';

  # The host's session.conf isn't usable inside the FHS /etc, so the private bus gets its own.
  busConfig = pkgs.writeText "${storePrefix}-dbus.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <type>session</type>
      <listen>unix:tmpdir=/tmp</listen>
      <auth>EXTERNAL</auth>
      <policy context="default">
        <allow send_destination="*" eavesdrop="true"/>
        <allow eavesdrop="true"/>
        <allow own="*"/>
      </policy>
    </busconfig>
  '';
  bus = ''dbus-run-session --config-file=${busConfig} --'';

  # Noxira resolves systemd-run to its real path then expects its netns helpers (unshare, nsenter,
  # slirp4netns, ip) beside it — true on a normal distro, but on NixOS each is its own store path.
  # Give it one directory of dereferenced copies and point the user manager's PATH at it.
  slirp4netnsWrapper = pkgs.writeShellScript "${storePrefix}-slirp4netns" ''
    # Disable IPv6 in the target's new network namespace once slirp4netns has configured it.
    # slirp4netns args end with: <target-pid> <ifname>
    tgt=; prev=
    for a; do tgt=$prev; prev=$a; done
    (
      d="$(dirname "$0")"
      sleep 2
      "$d/nsenter" -t "$tgt" -n "$d/sysctl" -qw \
        net.ipv6.conf.all.disable_ipv6=1 \
        net.ipv6.conf.default.disable_ipv6=1 2>/dev/null
    ) &
    exec "$(dirname "$0")/slirp4netns.real" "$@"
  '';

  toolbox = pkgs.runCommand "${storePrefix}-tools" { } ''
    mkdir -p $out/bin
    for b in \
      ${pkgs.systemd}/bin/systemd-run ${pkgs.systemd}/bin/systemctl \
      ${pkgs.util-linux}/bin/unshare ${pkgs.util-linux}/bin/nsenter ${pkgs.util-linux}/bin/mount \
      ${pkgs.iproute2}/bin/ip; do
      cp -L "$b" $out/bin/
    done
    cp -L ${pkgs.slirp4netns}/bin/slirp4netns $out/bin/slirp4netns.real
    cp -L ${slirp4netnsWrapper} $out/bin/slirp4netns
    # procps for the sysctl call in the wrapper
    cp -L ${pkgs.procps}/bin/sysctl $out/bin/
  '';

  # LD_PRELOAD shim the helper runs with (see memshim.c): lets its open("/proc/<pid>/mem", O_RDWR)
  # succeed where a non-root user in a userns that doesn't map uid 0 is denied, by routing memory
  # I/O through process_vm_readv/writev and, for executable-page writes, a root fd handed over by
  # the scoped fd-passer. It only ever touches the game process the helper already targets.
  memshim = pkgs.runCommandCC "${storePrefix}-memshim" { } ''
    mkdir -p $out/lib
    cc -shared -fPIC -O2 -o $out/lib/memshim.so ${./memshim.c} -ldl -lpthread
  '';

  # Noxira resolves the running game as the flatpak instance's top process (the outer bwrap),
  # not the Roblox engine inside it, and hands that pid to the memory helper — which then reads
  # the wrong /proc/<pid>/mem and is denied. This shim sits in the helper's place, rewrites a
  # wrapper-pid target to the real engine process (comm "Main", exe .../sober, most threads) and
  # its matching start time, then execs the real helper. It runs inside the sandbox pid namespace
  # and only ever inspects sandbox-visible /proc, so it grants no host access and leaks no
  # fingerprint. A no-op when the target already is the engine (so it is harmless on any host).
  helperShim = pkgs.writeShellScript "${storePrefix}-helper-shim" ''
    # NOXIRA_PID_SHIM
    dir=$(dirname "$0")
    real="$dir/noxira-runtime-helper.real"
    log=''${HOME:-/tmp}/noxira-helper-shim.log

    comm_of()  { cat /proc/"$1"/comm 2>/dev/null; }
    exe_of()   { readlink /proc/"$1"/exe 2>/dev/null; }
    nthreads() { set -- /proc/"$1"/task/*; [ -e "$1" ] && echo $# || echo 0; }
    ppid_of()  { local s r; s=$(cat /proc/"$1"/stat 2>/dev/null) || return 1; r=''${s#*) }; set -- $r; echo "$2"; }
    start_of() { local s r; s=$(cat /proc/"$1"/stat 2>/dev/null) || return 1; r=''${s#*) }; set -- $r; shift 19; echo "$1"; }
    is_engine() {
      [ -n "$1" ] || return 1
      [ "$(comm_of "$1")" = Main ] || return 1
      case "$(exe_of "$1")" in */sober) return 0 ;; *) return 1 ;; esac
    }
    is_descendant() { # pid ancestor
      local cur=$1 anc=$2 guard=0
      while [ -n "$cur" ] && [ "$cur" != 0 ] && [ "$cur" != 1 ]; do
        [ "$cur" = "$anc" ] && return 0
        cur=$(ppid_of "$cur") || return 1
        guard=$((guard + 1)); [ "$guard" -gt 40 ] && return 1
      done
      return 1
    }

    tp= expect=
    for a in "$@"; do
      [ "$expect" = pid ] && { tp=$a; expect=; }
      case "$a" in
        --target-pid) expect=pid ;;
        --target-pid=*) tp=''${a#--target-pid=} ;;
      esac
    done

    ep=
    if [ -n "$tp" ] && ! is_engine "$tp"; then
      best= bestt=-1
      for d in /proc/[0-9]*; do
        p=''${d#/proc/}
        is_engine "$p" || continue
        is_descendant "$p" "$tp" || continue
        t=$(nthreads "$p"); [ "$t" -gt "$bestt" ] && { bestt=$t; best=$p; }
      done
      if [ -z "$best" ]; then
        for d in /proc/[0-9]*; do
          p=''${d#/proc/}
          is_engine "$p" || continue
          t=$(nthreads "$p"); [ "$t" -gt "$bestt" ] && { bestt=$t; best=$p; }
        done
      fi
      ep=$best
    fi

    if [ -n "$ep" ] && [ "$ep" != "$tp" ]; then
      es=$(start_of "$ep")
      echo "$(date +%T) remap target-pid $tp -> $ep start -> $es" >>"$log" 2>/dev/null
      n=$#; i=0; expect=
      while [ "$i" -lt "$n" ]; do
        a=$1; shift
        [ "$expect" = pid ] && { a=$ep; expect=; }
        [ "$expect" = start ] && { a=$es; expect=; }
        case "$a" in
          --target-pid) expect=pid ;;
          --target-start) expect=start ;;
          --target-pid=*) a=--target-pid=$ep ;;
          --target-start=*) a=--target-start=$es ;;
        esac
        set -- "$@" "$a"
        i=$((i + 1))
      done
    else
      echo "$(date +%T) no remap (tp=$tp ep=$ep)" >>"$log" 2>/dev/null
    fi

    # The helper reads and writes the game's memory through these: the preload turns a denied
    # /proc/<pid>/mem open into process_vm_* (and, for code-page writes, a root fd from the passer).
    export LD_PRELOAD=${memshim}/lib/memshim.so
    export NOXIRA_FDPASS_SOCK=/run/noxira-fdpass/sock
    exec "$real" "$@"
  '';

  # Nested audio = stock pipewire + a separate pipewire-pulse (a hand-rolled single daemon never
  # serviced pulse clients). This drop-in adds two pulse tunnels to the host socket bound at
  # ${runtimeDir}/pulse-host (sink->host, source<-host) carrying generic device names, so the app
  # only ever sees those; nofail/reconnect ride out a host PipeWire restart.
  pwDropin = pkgs.writeText "${storePrefix}-pw.conf" ''
    context.modules = [
        { name = libpipewire-module-pulse-tunnel
            args = {
                pulse.server.address = "unix:${runtimeDir}/pulse-host"
                tunnel.mode = sink
                reconnect.interval.ms = 1000
                audio.position = [ FL FR ]
                stream.props = {
                    node.name = "${a.sinkNode}"
                    node.description = "${a.sinkDesc}"
                    media.class = "Audio/Sink"
                }
            }
            flags = [ nofail ]
        }
        { name = libpipewire-module-pulse-tunnel
            args = {
                pulse.server.address = "unix:${runtimeDir}/pulse-host"
                tunnel.mode = source
                reconnect.interval.ms = 1000
                audio.position = [ FL FR ]
                stream.props = {
                    node.name = "${a.sourceNode}"
                    node.description = "${a.sourceDesc}"
                    media.class = "Audio/Source"
                }
            }
            flags = [ nofail ]
        }
    ]
    context.objects = [
        { factory = metadata args = { metadata.name = default metadata.values = [
            { key = default.audio.sink value = { name = "${a.sinkNode}" } }
            { key = default.audio.source value = { name = "${a.sourceNode}" } } ] } }
    ]
  '';
  pwConfDir = pkgs.runCommand "${storePrefix}-pwcfg" { } ''
    mkdir -p $out/pipewire.conf.d
    cp ${pkgs.pipewire}/share/pipewire/pipewire.conf $out/pipewire.conf
    cp ${pkgs.pipewire}/share/pipewire/pipewire-pulse.conf $out/pipewire-pulse.conf
    cp ${pwDropin} $out/pipewire.conf.d/main.conf
  '';

  # WirePlumber is the session manager: without it playback streams are never linked to a sink,
  # so a client that opens an audio device hangs (introspection still answers). Device monitors
  # are disabled — it only manages the nested graph, never the host's real devices.
  wpDropin = pkgs.writeText "${storePrefix}-wp.conf" ''
    wireplumber.profiles = {
      main = {
        monitor.alsa = disabled
        monitor.alsa-midi = disabled
        monitor.bluez = disabled
        monitor.bluez-midi = disabled
        monitor.v4l2 = disabled
        monitor.libcamera = disabled
      }
    }
  '';
  wpConfDir = pkgs.runCommand "${storePrefix}-wpcfg" { } ''
    mkdir -p $out/wireplumber.conf.d
    cp ${pkgs.wireplumber}/share/wireplumber/wireplumber.conf $out/wireplumber.conf
    cp ${wpDropin} $out/wireplumber.conf.d/main.conf
  '';

  # Context handed to mkEntry so an override can reach the resolved helper paths.
  ctx = {
    inherit bus installer innerHome runtimeDir pwConfDir wpConfDir toolbox;
    pipewire = pkgs.pipewire;
    wireplumber = pkgs.wireplumber;
    systemd = pkgs.systemd;
    gnugrep = pkgs.gnugrep;
    pulseaudio = pkgs.pulseaudio;
  };

  defaultEntry = pkgs.writeShellScript "${storePrefix}-entry" ''
    case "''${1:-app}" in
      check) exec ${bus} "$0" with-keyring "$0" check-inner ;;
      app)
        export NOXIRA_USER_MANAGER=1
        export NOXIRA_CONNECT_MODE=user
        if [ ! -x ~/.local/opt/noxira/current/noxira ]; then
          mkdir -p ~/.local/bin
          sh ${installer}
        fi
        exec ${bus} "$0" with-keyring ~/.local/opt/noxira/current/noxira
        ;;
      # Like app, but trace the main Noxira process to debug instance-prep failures.
      # NOXIRA_TRACE_MANAGER also traces the user manager, so the instance-manager it spawns (whose
      # output journald would otherwise swallow) lands in /tmp/strace-usermgr.log. Trace outputs go to
      # the sandbox's own /tmp, never innerHome: the engine's flatpak gets a private /tmp but shares
      # HOME, and these dumps embed the real host paths that would otherwise leak to Hyperion.
      app-strace)
        export NOXIRA_USER_MANAGER=1 NOXIRA_TRACE_MANAGER=1
        exec ${bus} "$0" with-keyring strace -f -tt -y -s 300 \
          -e trace=network,process,file,ioctl \
          -o /tmp/strace-noxira-main.log \
          ~/.local/opt/noxira/current/noxira
        ;;
      # Noxira seeds each account from Sober's own data; run Sober here once so it sets that up
      # in the sandbox (never copy the host's: it holds the real Roblox login and user ID).
      sober) exec ${bus} "$0" with-keyring flatpak run org.vinegarhq.Sober ;;
      # Probe what Sober actually sees for DMI from inside Flatpak's own sandbox.
      sober-probe) exec ${bus} "$0" with-keyring flatpak run --command=sh org.vinegarhq.Sober -c '
        echo "class dmi id: $(ls /sys/class/dmi/id/ 2>&1 | tr "\n" " ")";
        echo "product_uuid: $(cat /sys/class/dmi/id/product_uuid 2>&1)";
        echo "product_serial: $(cat /sys/class/dmi/id/product_serial 2>&1)";
        echo "board_serial: $(cat /sys/class/dmi/id/board_serial 2>&1)";
        echo "firmware tables: $(ls /sys/firmware/dmi/tables/ 2>&1 | tr "\n" " ")"' ;;
      # Debugging from a host shell (not via the service, so outside the VPN namespace).
      run)
        shift
        exec ${bus} "$0" with-keyring "$@"
        ;;
      with-keyring)
        shift
        k=~/.local/share/keyrings
        if [ ! -e "$k/login.keyring" ]; then
          mkdir -p -m 700 "$k"
          printf '[keyring]\ndisplay-name=login\nctime=0\nmtime=0\nlock-on-idle=false\nlock-after=false\n' > "$k/login.keyring"
          printf login > "$k/default"
          chmod 600 "$k/login.keyring" "$k/default"
        fi
        printf "" | gnome-keyring-daemon --daemonize --unlock --components=secrets >/dev/null
        # Bring up nested audio (generic device names, playback tunnelled to the host) before the
        # app starts, so Sober's flatpak binds a ready pulse socket. It lives for the whole sandbox
        # and is NOT visible inside Sober's flatpak pid namespace, so Hyperion can't see it (see
        # pwDropin). stderr stays attached so breakage shows in the journal rather than silently.
        # A crashed prior run can leave a dead socket; drop it if pulse no longer answers.
        if [ -S "$XDG_RUNTIME_DIR/pulse/native" ] && ! timeout 2 ${pkgs.pulseaudio}/bin/pactl info >/dev/null 2>&1; then
          rm -f "$XDG_RUNTIME_DIR/pulse/native"
        fi
        if [ ! -S "$XDG_RUNTIME_DIR/pulse/native" ]; then
          ${pkgs.pipewire}/bin/pipewire -c ${pwConfDir}/pipewire.conf >/dev/null &
          for _ in $(seq 1 50); do [ -S "$XDG_RUNTIME_DIR/pipewire-0" ] && break; sleep 0.1; done
          ${pkgs.pipewire}/bin/pipewire-pulse -c ${pwConfDir}/pipewire-pulse.conf >/dev/null &
          WIREPLUMBER_CONFIG_DIR=${wpConfDir} ${pkgs.wireplumber}/bin/wireplumber -c ${wpConfDir}/wireplumber.conf >/dev/null &
          for _ in $(seq 1 50); do [ -S "$XDG_RUNTIME_DIR/pulse/native" ] && break; sleep 0.1; done
        fi
        # Noxira runs each Sober instance as a `systemd-run --user` transient unit and polls it with
        # `systemctl --user`; both connect to a user manager at $XDG_RUNTIME_DIR/systemd/private, which
        # only exists while `systemd --user` runs. Its cgroup2 comes from the Delegate=yes leaf bound
        # at /sys/fs/cgroup (see extraBwrapArgs), which the unshared cgroup namespace shows as root.
        if [ "''${NOXIRA_USER_MANAGER:-}" = 1 ] && [ ! -S "$XDG_RUNTIME_DIR/systemd/private" ]; then
          # systemd --user refuses to start unless sd_booted() finds this marker; the sandbox's /run
          # is a fresh tmpfs, so create it (an empty dir suffices).
          mkdir -p /run/systemd/system
          # Put the toolbox first on the PATH the manager hands to its units, so the instance-manager's
          # transient unit resolves systemd-run (and its sibling unshare/nsenter/slirp4netns) there.
          mkdir -p ~/.config/systemd
          printf '[Manager]\nDefaultEnvironment=PATH=${toolbox}/bin:/usr/bin:/usr/sbin\n' > ~/.config/systemd/user.conf
          # The sandbox's unit path has no base targets, so the manager can't reach default.target and
          # exits; point it at the ones systemd ships in its example dir. Using only that dir keeps the
          # session minimal — none of the host/FHS user services get pulled in.
          mgr="${pkgs.systemd}/lib/systemd/systemd --user"
          if [ "''${NOXIRA_TRACE_MANAGER:-}" = 1 ]; then
            mgr="strace -f -tt -y -s 200 -e trace=process,network,file -o /tmp/strace-usermgr.log $mgr"
          fi
          SYSTEMD_UNIT_PATH=${pkgs.systemd}/example/systemd/user $mgr &
          for _ in $(seq 1 50); do
            [ -S "$XDG_RUNTIME_DIR/systemd/private" ] && break
            sleep 0.1
          done
        fi
        # Interpose the pid-correction shim on the helper Noxira spawns (see helperShim). Two cases:
        # a Noxira self-update drops a fresh real ELF (no marker) -> stash it and install the shim; or
        # our shim is already there but stale (its embedded memshim path changed after a rebuild) ->
        # just refresh it. Comparing against ${helperShim} covers the rebuild case the marker check misses.
        nox=~/.local/opt/noxira/current
        hlp="$nox/bin/noxira-runtime-helper"
        install_helper_shim() {
          [ -e "$hlp" ] || return 0
          if ! head -c 200 "$hlp" 2>/dev/null | grep -q NOXIRA_PID_SHIM; then
            mv -f "$hlp" "$hlp.real"
            cp -f ${helperShim} "$hlp"
            chmod +x "$hlp"
          elif ! cmp -s ${helperShim} "$hlp"; then
            cp -f ${helperShim} "$hlp"
            chmod +x "$hlp"
          fi
        }
        install_helper_shim
        # Noxira self-updates the helper mid-session, dropping a raw ELF over the shim and silently
        # breaking Connect (the install above only runs at startup). Poll so a self-update re-shims.
        ( while :; do sleep 5; install_helper_shim; done ) &
        if [ ! -S /run/noxira/broker.sock ]; then
          mkdir -p /run/noxira /run/noxira/snapshot
          # Neutral leaf (not "noxira"): the broker mounts each instance at <inst>/profiles/instance-*
          # and that path is the one bind that shows in the engine's own /proc/self/mountinfo, so the
          # executor name must not appear in it. The broker takes this as --root; Noxira's main process
          # reaches instances over the broker socket, so it does not need the legacy path.
          inst=~/.local/share/rt/instances
          mkdir -p "$inst/share/noxira/profiles"
          if [ ! -f "$inst/bin/noxira-runtime-helper" ] || \
             [ "$nox/share/noxira/VERSION" -nt "$inst/bin/noxira-runtime-helper" ]; then
            for d in bin lib plugins share/noxira; do
              rm -rf "$inst/$d"
              cp -a "$nox/$d" "$inst/$d"
            done
            mkdir -p "$inst/Build"
            cp -f "$nox/bin/noxira-runtime-helper.real" "$inst/Build/noxira-runtime-helper" 2>/dev/null \
              || cp -f "$nox/bin/noxira-runtime-helper" "$inst/Build/noxira-runtime-helper"
            mkdir -p "$inst/share/noxira/profiles"
          fi
          "$nox/bin/noxira-runtime-broker" \
              --root "$inst" \
              --socket /run/noxira/broker.sock \
              --idle 0 --test-mode --foreground >~/broker.log 2>&1 &
          for _ in $(seq 1 30); do [ -S /run/noxira/broker.sock ] && break; sleep 0.1; done
        fi
        exec "$@"
        ;;
      check-inner)
        echo "hostname: $(cat /proc/sys/kernel/hostname)"
        echo "machine-id: $(cat /etc/machine-id) / $(cat /var/lib/dbus/machine-id)"
        for f in product_uuid product_serial board_serial sys_vendor; do
          echo "dmi $f: $(cat /sys/class/dmi/id/$f)"
        done
        echo "interfaces: $(ls /sys/class/net 2>&1 | tr '\n' ' ')"
        ip -brief link 2>&1
        echo "home: $(ls -A ~ | tr '\n' ' ')"
        echo "/dev: $(ls /dev | tr '\n' ' ')"
        echo "/run/user: $(ls -A ${runtimeDir} | tr '\n' ' ')"
        echo "session bus: ''${DBUS_SESSION_BUS_ADDRESS:-none}, DISPLAY: ''${DISPLAY:-none}"
        printf probe | secret-tool store --label=noxira-sandbox-check noxira-sandbox check
        echo "keyring: $(secret-tool lookup noxira-sandbox check 2>&1)"
        secret-tool clear noxira-sandbox check
        echo "firmware: $(ls /sys/firmware/ 2>&1)"
        echo "firmware/dmi: $(ls -la /sys/firmware/dmi/ 2>&1)"
        echo "firmware/dmi/tables symlink: $(readlink /sys/firmware/dmi/tables 2>&1)"
        echo "dmi tables: $(ls /sys/firmware/dmi/tables/ 2>&1)"
        echo "dmi tables (via devices): $(ls /sys/devices/virtual/dmi/tables/ 2>&1)"
        echo "dmi tables entry: $(od -A x -t x1 /sys/firmware/dmi/tables/smbios_entry_point 2>&1 | head -2)"
        echo "nix daemon socket: $(ls /nix/var/nix/daemon-socket 2>&1)"
        # cgroup2 surface audit. Only the service's own delegated cgroup leaf is bound, so the cgroup
        # namespace shows it as "0::/" and lists only our own sub-cgroups — "host slices leaked" must
        # be 0 (the host's user.slice/system.slice/etc. stay hidden). io.stat may list block-device
        # maj:min (generic, not serials). The mountinfo root reads "/../.." which is cosmetic.
        echo "cgroup self: $(cat /proc/self/cgroup 2>&1)"
        echo "cgroup controllers: $(cat /sys/fs/cgroup/cgroup.controllers 2>&1)"
        echo "cgroup entries: $(ls /sys/fs/cgroup 2>&1 | tr '\n' ' ')"
        echo "host slices leaked (want 0): $(ls /sys/fs/cgroup 2>&1 | ${pkgs.gnugrep}/bin/grep -c '\.slice')"
        echo "cgroup io.stat: $(cat /sys/fs/cgroup/io.stat 2>&1 | tr '\n' ' ')"
        vulkaninfo --summary 2>&1 | grep -E 'deviceName|driverName|ERROR' | head -4
        echo "audio sinks: $(${pkgs.pulseaudio}/bin/pactl list sinks short 2>&1 | tr '\n' ' ')"
        echo "audio sources: $(${pkgs.pulseaudio}/bin/pactl list sources short 2>&1 | tr '\n' ' ')"
        echo "audio name leak (want empty): $(${pkgs.pulseaudio}/bin/pactl list 2>&1 | ${pkgs.gnugrep}/bin/grep -Ei 'FiiO|K702|fifine|\bOBS([^o]|$)|Radeon|GB203|usb-' | sort -u | tr '\n' ' ')"
        echo "audio stream test (want ok): $(head -c 96000 /dev/zero | timeout 8 ${pkgs.pulseaudio}/bin/pacat --playback --rate=48000 --channels=2 --format=s16le >/dev/null 2>&1 && echo ok || echo FAILED)"
        echo "dns: $(grep -m1 nameserver /etc/resolv.conf)"
        echo "exit IP: $(curl -fsS --max-time 15 https://ifconfig.me 2>&1)"
        ;;
    esac
  '';

  entry = if mkEntry == null then defaultEntry else mkEntry ctx;

  # A curated font set replaces the host's large font list (a strong fingerprint); locale/timezone
  # are wired via env below to match a persona without pinning a city.
  # Real files, not store symlinks: Flatpak doesn't expose /nix/store to the nested app.
  fontSet = pkgs.runCommand "${storePrefix}-fset" { } ''
    mkdir -p $out
    for p in ${lib.escapeShellArgs (fontPkgs pkgs)}; do
      cp -rL --no-preserve=mode "$p/share/fonts/." $out/
    done
  '';
  # Replaces all of /etc/fonts: the host's conf.d lists every host font directory.
  fontsEtc = pkgs.runCommand "${storePrefix}-fconf" { } ''
    mkdir -p $out/conf.d
    cp -L ${pkgs.fontconfig.out}/etc/fonts/conf.d/*.conf $out/conf.d/
    cat > $out/fonts.conf <<'EOF'
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <dir>${innerHome}/.local/share/fonts</dir>
      <cachedir prefix="xdg">fontconfig</cachedir>
      <include ignore_missing="yes">/etc/fonts/conf.d</include>
    </fontconfig>
    EOF
  '';
  localeArchive = pkgs.glibcLocales.override {
    allLocales = false;
    locales = [ "${locale}/UTF-8" ];
  };

  env = pkgs.buildFHSEnv {
    name = "${storePrefix}-env";
    inherit (pkgs.appimageTools.defaultFhsEnvArgs) multiPkgs;
    targetPkgs =
      p:
      pkgs.appimageTools.defaultFhsEnvArgs.targetPkgs p
      ++ lib.optional needsFlatpak flatpakPatched
      ++ (with p; [
        curl openssl gnutar gzip getconf gnused gawk gnugrep iproute2 vulkan-tools strace
      ])
      ++ lib.optionals needsUserSystemd (with p; [ systemd slirp4netns ])
      ++ lib.optionals needsKeyring (with p; [ dbus gnome-keyring libsecret ])
      ++ lib.optional needsBrowser p.chromium
      ++ extraTargetPkgs p;
    unshareUts = true;
    unshareIpc = true;
    unsharePid = true;
    unshareCgroup = true;
    privateTmp = true;
    dieWithParent = true;
    chdirToPwd = false;
    # Appended last, so these cover buildFHSEnv's host binds (/dev, /sys, /home, /run, /var, ...).
    extraBwrapArgs =
    lib.optionals unshareUser [
      "--unshare-user" "--uid 0" "--gid 0" "--cap-add ALL"
    ]
    ++ [
      "--new-session"
      "--hostname ${hostname}"
      "--unsetenv DISPLAY"
      "--unsetenv DBUS_SESSION_BUS_ADDRESS"
      "--unsetenv XAUTHORITY"
      "--setenv APPIMAGE_EXTRACT_AND_RUN 1"
      "--setenv QT_QPA_PLATFORM wayland"
      "--setenv BROWSER chromium"
      "--setenv NIXOS_OZONE_WL 1"
      # The session defaults to the AMD iGPU (so the dGPU can go to VFIO); only the RTX is exposed here.
      "--setenv VK_DRIVER_FILES /run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json"
      "--setenv __EGL_VENDOR_LIBRARY_FILENAMES /run/opengl-driver/share/glvnd/egl_vendor.d/10_nvidia.json"
      "--setenv __GLX_VENDOR_LIBRARY_NAME nvidia"
      "--setenv TZ ${timezone}"
      "--setenv TZDIR ${pkgs.tzdata}/share/zoneinfo"
      "--setenv LANG ${locale}"
      "--setenv LC_ALL ${locale}"
      "--setenv LOCALE_ARCHIVE ${localeArchive}/lib/locale/locale-archive"
      # A store path here would leak into Flatpak, where it doesn't exist.
      "--unsetenv FONTCONFIG_FILE"
      ''--ro-bind ${fontsEtc} "$(readlink -f /etc/fonts)"''
      "--setenv USER ${innerUser}"
      "--setenv LOGNAME ${innerUser}"
      "--setenv USERNAME ${innerUser}"
      "--setenv HOME ${innerHome}"
      "--chdir ${innerHome}"

      # The nix-daemon socket would let it build or fetch into the store as this user.
      "--tmpfs /nix/var"

      "--dev /dev"
    ]
    # Bind only the chosen /dev/dri nodes, not the whole dir: it also holds udev symlinks that name
    # the hardware (rtx5080 -> card0, amd-igpu -> card1) and a by-path/ dir that leaks the PCI address.
    ++ lib.concatMap (n: [ "--dev-bind /dev/dri/${n} /dev/dri/${n}" ]) driNodes
    ++ [
      "--dev-bind-try /dev/nvidiactl /dev/nvidiactl"
      "--dev-bind-try /dev/nvidia0 /dev/nvidia0"
      "--dev-bind-try /dev/nvidia-modeset /dev/nvidia-modeset"
      "--dev-bind-try /dev/nvidia-uvm /dev/nvidia-uvm"
      "--dev-bind-try /dev/nvidia-uvm-tools /dev/nvidia-uvm-tools"
      # slirp4netns creates a tap inside each instance's own netns; it still exits via this tunnel.
      "--dev-bind-try /dev/net/tun /dev/net/tun"

      # Only what GPU enumeration and CPU topology need; NIC MACs and disk serials stay hidden.
      "--tmpfs /sys"
      "--ro-bind /sys/dev /sys/dev"
      # Flatpak's inner bwrap only passes /sys/{block,bus,class,dev,devices}; bind the fake tables
      # under /sys/devices/virtual/dmi/tables and symlink /sys/firmware/dmi/tables -> there.
      "--ro-bind ${dmiTables} /sys/devices/virtual/dmi/tables"
      "--symlink ../../devices/virtual/dmi/tables /sys/firmware/dmi/tables"
      # /sys/class/drm is NOT bound: its connector subdirs (cardN-DP-*/edid) expose the monitor's
      # make, model and serial. Rendering goes through the /dev/dri nodes and the PCI device below.
      "--ro-bind /sys/devices/system/cpu /sys/devices/system/cpu"
      # Flatpak reads /sys/module/nvidia/version to pick the matching GL runtime. Metadata only.
      "--ro-bind-try /sys/module/nvidia /sys/module/nvidia"
      # Bind the GPU's sysfs attribute files but SKIP its symlinks: firmware_node (host ACPI
      # namespace path), iommu/iommu_group (host IOMMU topology) and consumer/driver/subsystem leak
      # host firmware/topology strings that Hyperion can readlink. They already dangle in the jail
      # (their targets aren't bound) so nothing ever follows them; enumeration needs only the
      # attribute files (vendor/device/subsystem_*/class/revision/config/uevent/...). The bare $()
      # is emitted into bwrap's cmd=() array unquoted, so it word-splits into one --ro-bind per file.
      ''$(g="$(readlink -f /sys/bus/pci/devices/${gpu})"; for e in "$g"/*; do [ -L "$e" ] || printf -- "--ro-bind %s %s " "$e" "$e"; done)''
      "--ro-bind ${dmiId} /sys/devices/virtual/dmi/id"
      "--symlink ../../devices/virtual/dmi/id /sys/class/dmi/id"
      # systemd --user needs a writable cgroup2; bind the service's own Delegate=yes leaf (resolved
      # from /proc/self/cgroup at launch) to /sys/fs/cgroup, where the unshared cgroup ns shows it as
      # root. Only our subtree is exposed; host cgroup/service names stay hidden.
      ''--bind "/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)" /sys/fs/cgroup''
      # No overmounts inside /proc: the kernel then refuses the nested proc mount flatpak (Sober) needs.

      "--tmpfs /home"
      "--bind ${sandboxHome} ${innerHome}"
      # Sober is a user flatpak; its installation is shared read-only, its data stays in the sandbox.
      "--ro-bind-try ${flatpakSrc} ${innerHome}/.local/share/flatpak"
      # Flatpak forwards this directory to the nested app as /run/host/user-fonts.
      "--ro-bind ${fontSet} ${innerHome}/.local/share/fonts"

      "--tmpfs /run"
      "--ro-bind /run/opengl-driver /run/opengl-driver"
      "--ro-bind-try /run/opengl-driver-32 /run/opengl-driver-32"
      "--dir ${runtimeDir}"
      "--chmod 0700 ${runtimeDir}"
      "--bind ${waylandSrc} ${runtimeDir}/${waylandDisplay}"
    ]
    # Host pulse socket bound off the default path; the nested PipeWire serves pulse/native and
    # tunnels here, so even pulse sink/source descriptions (the real DAC/EQ/mic/OBS/GPU-HDMI names)
    # are never what the app enumerates. pipewire-0 stays unbound, so pw-dump can't fingerprint it.
    ++ lib.optional a.enable "--bind-try ${runtimeDir}/pulse/native ${runtimeDir}/pulse-host"
    ++ extraEnvArgs
    ++ [
      "--tmpfs /var"
      "--ro-bind ${machineIdFile} /var/lib/dbus/machine-id"
      # buildFHSEnv's /etc/machine-id, /etc/passwd and /etc/group symlink into the host /etc mounted
      # at /.host-etc; override those symlink targets with the persona set.
      "--ro-bind ${machineIdFile} /.host-etc/machine-id"
      "--ro-bind ${fakePasswd} /.host-etc/passwd"
      "--ro-bind ${fakeGroup} /.host-etc/group"
      # /etc/hosts is a symlink chain ending in the store (unlike passwd/group), so bwrap can't
      # mount on /.host-etc/hosts; bind over the resolved target the way resolv.conf does.
      ''--ro-bind ${fakeHosts} "$(readlink -f /etc/hosts)"''
      # Put the netns resolver at the end of resolv.conf's symlink chain (it ends in the store).
      ''--ro-bind-try /etc/netns/${ns}/resolv.conf "$(readlink -f /etc/resolv.conf)"''
      ''--ro-bind ${gaiConf} "$(readlink -f /etc/gai.conf)"''
      "--symlink /.host-etc/gai.conf /etc/gai.conf"
      ''--ro-bind ${nsswitchConf} "$(readlink -f /etc/nsswitch.conf)"''
      "--symlink /.host-etc/nsswitch.conf /etc/nsswitch.conf"

      # buildFHSEnv passes the whole host /etc through at /.host-etc. The persona binds above cover
      # passwd/group/machine-id/hosts, but the rest still names the real user and a unique, persona-
      # surviving machine fingerprint to any outer-sandbox process (the engine's flatpak rebinds its
      # own /etc, so this is an executor-side leak, not one Hyperion sees): the passwd-/group-/shadow-
      # backups and subuid/subgid carry the username; /etc/ssh holds the host keys (ssh-ed25519 …
      # root@<hostname>); /etc/nixos the whole config. Mask them. These aren't symlink targets of the
      # inner FHS /etc and nothing in the sandbox uses them, so masking is side-effect-free (unlike
      # /.host-etc/static, which the inner /etc dereferences and must stay).
      "--ro-bind /dev/null /.host-etc/passwd-"
      "--ro-bind /dev/null /.host-etc/group-"
      "--ro-bind-try /dev/null /.host-etc/shadow-"
      "--ro-bind-try /dev/null /.host-etc/subuid"
      "--ro-bind-try /dev/null /.host-etc/subgid"
      "--ro-bind-try /dev/null /.host-etc/adjtime"
      # The NixOS etc-activation manifest lists real paths (incl. ssh/authorized_keys.d/<user>).
      "--ro-bind /dev/null /.host-etc/.clean"
      "--tmpfs /.host-etc/ssh"
      "--tmpfs /.host-etc/nixos"
      "--tmpfs /.host-etc/NetworkManager"
      "--tmpfs /.host-etc/wpa_supplicant"

      "--tmpfs /root"
      "--tmpfs /mnt"
      "--tmpfs /opt"
      "--tmpfs /srv"
      "--tmpfs /boot"
      "--tmpfs /efi"
    ]
    ++ map (c: "--cap-add ${c}") extraCapabilities
    ++ extraBwrapArgs;
    runScript = entry;
  };

  launcher = pkgs.writeShellScriptBin command ''
    set -eu
    mode=''${1:-app}
    case "$mode" in ${lib.concatStringsSep "|" modes}) ;; *) echo "usage: ${command} [${lib.concatStringsSep "|" modes}]" >&2; exit 2 ;; esac
    ${pkgs.systemd}/bin/systemctl start "${serviceName}$mode.service"
    if [ "$mode" = check ]; then
      unit=${serviceName}check.service
      id=$(${pkgs.systemd}/bin/systemctl show -p InvocationID --value "$unit")
      while ${pkgs.systemd}/bin/systemctl --quiet is-active "$unit"; do ${pkgs.coreutils}/bin/sleep 0.5; done
      exec ${pkgs.systemd}/bin/journalctl "_SYSTEMD_INVOCATION_ID=$id" -o cat --no-pager
    fi
  '';

  # Static NixOS config the module merges. The config-dependent pia-wg-gen wiring stays in the module.
  systemConfig = {
    environment.systemPackages = [ launcher ];

    systemd.tmpfiles.rules = [
      "d ${sandboxHome} 0700 ${user} users -"
      "d ${flatpakSrc} 0755 ${user} users -"
    ];

    services.pia-confinement.tunnels.${ns} = {
      region = p'.region;
      inUseCheck = "${pkgs.systemd}/bin/systemctl list-units --state=active --no-legend '${serviceName}*' | ${pkgs.gnugrep}/bin/grep -q .";
    };
    vpnNamespaces.${ns} = {
      namespaceAddress = p'.namespaceAddress;
      bridgeAddress = p'.bridgeAddress;
      namespaceAddressIPv6 = p'.namespaceAddressIPv6;
      bridgeAddressIPv6 = p'.bridgeAddressIPv6;
    };
    # Same v6-less fix as the primary tunnel in pia.nix.
    systemd.services.${ns}.serviceConfig.ExecStartPost =
      "${lib.getExe' pkgs.iproute2 "ip"} -6 addr flush dev ${ns}-br scope global";

    systemd.services.${serviceName} = {
      description = "${displayName} sandbox (%i), confined to the ${ns} PIA netns";
      vpnConfinement = {
        enable = confineVpn;
        vpnNamespace = ns;
      };
      serviceConfig = {
        Type = "exec";
        User = user;
        Group = "users";
        ExecStart = "${env}/bin/${storePrefix}-env %i";
        # Hand this unit's cgroup subtree to the sandboxed user so the in-sandbox `systemd --user`
        # can create the cgroups its `systemd-run --user` instances live in.
        Delegate = true;
      };
      environment = {
        HOME = innerHome;
        XDG_RUNTIME_DIR = runtimeDir;
        WAYLAND_DISPLAY = waylandDisplay;
      };
    };

    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            subject.user == "${user}" &&
            action.lookup("unit").indexOf("${serviceName}") == 0) {
          return polkit.Result.YES;
        }
      });
    '';
  };
in
{
  inherit env launcher systemConfig;
  inherit ns serviceName;
}
