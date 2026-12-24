# Noxira (plus the Sober it manages) in the generic app-sandbox builder (packages/app-sandbox):
# own home, fake machine-id/DMI/group/passwd/hostname, minimal /dev, /sys and /run, no session bus
# or host X11, nested-PipeWire audio, all traffic through a fail-closed PIA tunnel. Shares the host
# kernel and GPU driver, so a kernel/driver exploit escapes and GPU model/UUID stay readable.
# `noxira-sandbox` installs on first run then launches; `noxira-sandbox check` logs what leaks
# (journalctl -u noxira-sandbox@check). All persona/behaviour knobs are options below.
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.services.noxira-sandbox;

  # Per-install persona (machine-id + DMI serials/UUID) from the private input, so these are unique
  # to this machine rather than the public repo's shared constants. Falls back to the old constants
  # until the private file lands in the locked input (push private, then `nix flake update private`).
  personaFile = inputs.private + "/system/home/app/other/noxira-persona.nix";
  persona =
    if builtins.pathExists personaFile then
      import personaFile
    else
      {
        machineId = "f7c6d0d3ada1e9e2d40477e7a3423224";
        dmi = {
          productSerial = "EA6FA0CA9419";
          boardSerial = "FD23A6026B7A41";
          productUuid = "2222bc49-7aef-4373-9f32-17da27cdab84";
        };
      };

  installer = pkgs.fetchurl {
    url = "https://gitlab.com/Noxira-team/Noxira/-/raw/main/install.sh";
    hash = "sha256-KxtMA8oQ2XYWE/2+35vr2pzeP1QfYLwSkKgzwHlXNoc=";
  };

  # Scoped root fd-passer. The helper can read game memory with process_vm_readv and write data
  # pages with process_vm_writev, but writing the executor stub onto an executable page needs a
  # FOLL_FORCE write, i.e. an O_RDWR /proc/<pid>/mem fd — which only root can open while Hyperion
  # holds the game non-dumpable. This runs as root in the host (init) pid namespace, and on each
  # connection uses SO_PEERCRED to find the caller, locates the one Sober engine whose pid namespace
  # descends from the caller's (so it can only ever be asked for its own sandbox's game), opens that
  # process's /proc/<pid>/mem and passes just that fd back over SCM_RIGHTS. It opens nothing else and
  # ignores any client-supplied hint, so it grants the sandbox no path to the host and no other pid.
  fdSockDir = "/run/noxira-fdpass";
  fdPasser = pkgs.writeText "noxira-fdpass.py" ''
    import os, socket, struct, sys, fcntl, glob, array
    SOCK = sys.argv[1]
    NS_GET_PARENT = (0xb7 << 8) | 0x2

    # Callers in the host (init) pid-ns are rejected: the strict-descendant test below authenticates
    # the engine, not the caller, and every sandbox engine descends from init, so without this any
    # host uid-1000 process could ask for the engine's mem fd. The legitimate caller runs inside the
    # sandbox's own unshared pid-ns (never init); an attacker who unshares to dodge this check lands
    # in a sibling ns that isn't on the engine's parent chain, so find_game then denies it.
    try: INIT_PIDNS_INO = os.stat("/proc/1/ns/pid").st_ino
    except OSError: INIT_PIDNS_INO = None

    def pidns_ino(pid):
        try: return os.stat(f"/proc/{pid}/ns/pid").st_ino
        except OSError: return None

    def is_strict_descendant_pidns(child_pid, ancestor_ino):
        # The real engine sits in flatpak's NESTED pid-ns, strictly below the caller's; a decoy the
        # sandbox spawns directly (comm "Main", a self-made exe ending /app/bin/sober) shares the
        # caller's ns. Require a strict descendant — reject same-ns — so that spoof isn't selected.
        try:
            fd = os.open(f"/proc/{child_pid}/ns/pid", os.O_RDONLY)
        except OSError:
            return False
        try:
            if os.fstat(fd).st_ino == ancestor_ino:
                return False
            for _ in range(40):
                try:
                    parent = fcntl.ioctl(fd, NS_GET_PARENT)
                except OSError:
                    return False
                os.close(fd); fd = parent
                if os.fstat(fd).st_ino == ancestor_ino:
                    return True
            return False
        finally:
            try: os.close(fd)
            except OSError: pass

    def find_game(peer_pid):
        peer_ino = pidns_ino(peer_pid)
        if peer_ino is None: return None, "no peer pidns"
        best = None
        for d in glob.glob("/proc/[0-9]*"):
            p = d.split("/")[-1]
            try:
                if open(f"{d}/comm").read().strip() != "Main": continue
                if not os.readlink(f"{d}/exe").endswith("/app/bin/sober"): continue
            except OSError:
                continue
            if is_strict_descendant_pidns(p, peer_ino):
                try: n = len(os.listdir(f"{d}/task"))
                except OSError: n = 0
                if best is None or n > best[1]: best = (int(p), n)
        if best is None: return None, "no sandboxed Sober Main under peer pidns"
        return best[0], None

    def serve():
        if os.path.exists(SOCK): os.unlink(SOCK)
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.bind(SOCK); os.chmod(SOCK, 0o666); s.listen(16)
        print(f"fd-passer listening on {SOCK}", flush=True)
        while True:
            c, _ = s.accept()
            try:
                cred = c.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i"))
                peer_pid, peer_uid, peer_gid = struct.unpack("3i", cred)
                if peer_uid != 1000:
                    print(f"peer pid={peer_pid} uid={peer_uid}: DENY (uid)", flush=True)
                    c.sendall(b"E"); c.close(); continue
                peer_pidns = pidns_ino(peer_pid)
                if INIT_PIDNS_INO is None or peer_pidns is None or peer_pidns == INIT_PIDNS_INO:
                    print(f"peer pid={peer_pid}: DENY (caller in host pidns)", flush=True)
                    c.sendall(b"E"); c.close(); continue
                try: req = c.recv(256).decode("latin-1").strip()
                except OSError: req = ""
                parts = req.split()
                op = parts[0] if parts else "mem"
                gpid, err = find_game(peer_pid)
                if gpid is None:
                    print(f"peer pid={peer_pid} uid={peer_uid}: DENY ({err})", flush=True)
                    c.sendall(b"E"); c.close(); continue
                # Pin the engine via an O_PATH dir fd and re-confirm comm/exe on it, then do every
                # open relative to that fd. A pid reused between find_game and the open (e.g. by a
                # root process) can't be substituted: openat on the stale fd fails rather than
                # resolving the recycled pid.
                try:
                    pfd = os.open(f"/proc/{gpid}", os.O_PATH | os.O_DIRECTORY)
                except OSError:
                    c.sendall(b"E"); c.close(); continue
                try:
                    with os.fdopen(os.open("comm", os.O_RDONLY, dir_fd=pfd)) as f:
                        ok = f.read().strip() == "Main"
                    ok = ok and os.readlink("exe", dir_fd=pfd).endswith("/app/bin/sober")
                    if not ok:
                        print(f"peer pid={peer_pid}: DENY (pin recheck failed)", flush=True)
                        c.sendall(b"E"); continue
                    # "mem" -> the engine's address space (FOLL_FORCE read+write).
                    if op == "mem":
                        fd = os.open("mem", os.O_RDWR, dir_fd=pfd)
                        c.sendmsg([b"O"], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))])
                        os.close(fd)
                        print(f"peer pid={peer_pid} uid={peer_uid}: PASS /proc/{gpid}/mem", flush=True)
                    # "fd N" / "readlink N" -> one of the engine's own call memfds. Anchored to
                    # /memfd: so this can never be coerced into a root O_RDWR open of a real host
                    # inode; the noxira name keeps it to the executor's own descriptors.
                    elif op in ("fd", "readlink") and len(parts) >= 2 and parts[1].isdigit():
                        n = int(parts[1]); rel = f"fd/{n}"
                        try: target = os.readlink(rel, dir_fd=pfd)
                        except OSError as e:
                            print(f"peer pid={peer_pid}: DENY {op} {n} ({e})", flush=True)
                            c.sendall(b"E"); continue
                        if not (target.startswith("/memfd:") and "noxira" in target):
                            print(f"peer pid={peer_pid}: DENY {op} {n} (not a noxira memfd: {target})", flush=True)
                            c.sendall(b"E"); continue
                        if op == "readlink":
                            c.sendall(b"L" + target.encode("latin-1"))
                            print(f"peer pid={peer_pid} uid={peer_uid}: LINK {rel} -> {target}", flush=True)
                        else:
                            fd = os.open(rel, os.O_RDWR, dir_fd=pfd)
                            c.sendmsg([b"O"], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))])
                            os.close(fd)
                            print(f"peer pid={peer_pid} uid={peer_uid}: PASS {rel} ({target})", flush=True)
                    else:
                        print(f"peer pid={peer_pid}: DENY bad req {req!r}", flush=True)
                        c.sendall(b"E")
                finally:
                    os.close(pfd)
            except Exception as e:
                print(f"error: {e}", flush=True)
                try: c.sendall(b"E")
                except OSError: pass
            finally:
                c.close()

    serve()
  '';

  # Wayland socket the engine connects to, fronted by two graphical-session proxies (see noxira.nix):
  # the wl_output scrub proxy (strips the monitor make/model/EDID-serial fingerprint) chains in front
  # of the way-secure security-context socket (Hyprland denies screencopy, data-control and virtual
  # keyboard/pointer to clients on it, so the executor can't screenshot the desktop, read the
  # clipboard, or synthesise input into other windows). Normal rendering is unaffected. The scrub
  # proxy's socket lives in a dedicated runtime dir, so its generic wayland-1 name (not wayland-noxira)
  # keeps the executor's name out of the engine's /proc/self/mountinfo where the source path is visible.
  # wl-proxy's acceptor numbers from 1, so in an otherwise-empty dir it deterministically picks wayland-1.
  waylandSecureSocket = "/run/user/${toString cfg.uid}/noxira-wl/wayland-1";

  sandbox = import ../../../../packages/app-sandbox { inherit lib pkgs; } {
    inherit installer;
    flatpakDir = cfg.flatpakDir;
    waylandHostSocket = waylandSecureSocket;
    inherit (cfg)
      appName displayName user uid ns innerUser hostname modes sandboxHome
      machineId timezone locale gpu driNodes dmi audio pia
      needsFlatpak needsKeyring needsUserSystemd needsBrowser confineVpn
      unshareUser waylandDisplay extraBwrapArgs extraEnvArgs;
    # Hyperion marks the game process non-dumpable, so its /proc/<pid>/mem is root-owned and a
    # relaxed ptrace_scope would not help; the helper needs CAP_SYS_PTRACE to pass ptrace_may_access.
    # Data reads/writes go through process_vm_readv/writev (no PTRACE_ATTACH, so Hyperion's
    # single-tracer guard never fires); code-page writes go through a root /proc/<pid>/mem fd the
    # fd-passer below hands over. Sober's own bwrap keeps CapEff=0, so Hyperion gains nothing.
    extraCapabilities = [ "CAP_SYS_PTRACE" ];
    storePrefix = "rt";
    fontPkgs = _: cfg.fontPackages;
    extraTargetPkgs = _: cfg.extraPackages;
  };
in
{
  options.services.noxira-sandbox = {
    enable = lib.mkEnableOption "the Noxira bubblewrap sandbox" // { default = true; };

    user = lib.mkOption {
      type = lib.types.str;
      default = "stefan";
      description = "Host user the sandbox service runs as.";
    };
    uid = lib.mkOption {
      type = lib.types.int;
      default = 1000;
    };
    appName = lib.mkOption {
      type = lib.types.str;
      default = "noxira";
      description = "Prefix for the command, service and sandbox derivations.";
    };
    displayName = lib.mkOption {
      type = lib.types.str;
      default = "Noxira";
    };
    ns = lib.mkOption {
      type = lib.types.str;
      default = "app0";
      description = "PIA netns and bridge name.";
    };
    sandboxHome = lib.mkOption {
      type = lib.types.str;
      # Off /home/<user>: the engine can read its own /proc/self/mountinfo (not gated by the
      # non-dumpable flag), and every bind's root field shows the real host source path, leaking
      # the username despite the persona. A neutral /var/lib path keeps it out of mountinfo.
      default = "/var/lib/rt-data";
      description = "Host path used as the sandbox's home directory.";
    };
    flatpakDir = lib.mkOption {
      type = lib.types.str;
      # Same reason as sandboxHome: off /home/<user> so the flatpak binds don't leak the username in
      # the engine's mountinfo; dedicated (Sober only) so the host's other flatpaks aren't exposed.
      default = "/var/lib/rt-flatpak";
      description = "Host flatpak installation shared read-only into the sandbox.";
    };
    innerUser = lib.mkOption {
      type = lib.types.str;
      default = "player";
      description = "Persona username the app sees instead of the real one.";
    };
    hostname = lib.mkOption {
      type = lib.types.str;
      default = "localhost";
    };
    modes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "app" "check" "sober" "sober-probe" ];
      description = "Launcher-accepted modes.";
    };

    machineId = lib.mkOption {
      type = lib.types.str;
      default = persona.machineId;
    };
    timezone = lib.mkOption {
      type = lib.types.str;
      default = "Europe/London";
    };
    locale = lib.mkOption {
      type = lib.types.str;
      default = "en_GB.UTF-8";
    };
    fontPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = with pkgs; [ dejavu_fonts liberation_ttf noto-fonts-color-emoji ];
      description = "Curated font set shown to the app in place of the host's.";
    };

    gpu = lib.mkOption {
      type = lib.types.str;
      default = "0000:01:00.0";
      description = "PCI address whose sysfs dir is bound for GPU enumeration.";
    };
    driNodes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "card0" "renderD129" ];
      description = "/dev/dri nodes bound into the sandbox (names, not the whole dir).";
    };

    dmi = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = persona.dmi;
      description = "Overrides for DMI/SMBIOS persona fields (see dmiDefaults in the builder).";
    };
    audio = lib.mkOption {
      type = lib.types.attrsOf (lib.types.either lib.types.str lib.types.bool);
      default = { };
      description = "Nested-PipeWire audio overrides (enable, sinkNode/Desc, sourceNode/Desc).";
    };
    pia = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "PIA netns overrides (region, namespace/bridge v4/v6 addresses).";
    };

    needsFlatpak = lib.mkOption { type = lib.types.bool; default = true; };
    needsKeyring = lib.mkOption { type = lib.types.bool; default = true; };
    needsUserSystemd = lib.mkOption { type = lib.types.bool; default = true; };
    needsBrowser = lib.mkOption { type = lib.types.bool; default = true; };
    confineVpn = lib.mkOption { type = lib.types.bool; default = true; };
    unshareUser = lib.mkOption {
      type = lib.types.bool;
      # Kept false: --unshare-user --uid 0 makes the nested flatpak/gnome-keyring abort on
      # capability drops ("failed dropping capabilities -11"), killing the Sober instance and so
      # Connect. The CAP_SYS_PTRACE grant is then inert, so injection rides the root fd-passer and
      # process_vm works via the host-wide ptrace_scope=0 below.
      default = false;
      description = "User-namespace isolation: gives CAP_SYS_PTRACE scoped to the sandbox only.";
    };
    waylandDisplay = lib.mkOption { type = lib.types.str; default = "wayland-1"; };

    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Extra packages added to the FHS env.";
    };
    extraEnvArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra bwrap --setenv args.";
    };
    extraBwrapArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # Reach the fd-passer socket from inside the sandbox. Bound (not ro-bound) so connect()
      # succeeds; the dir is root-owned 0755, so the uid-1000 sandbox still cannot write into it.
      default = [ "--bind-try ${fdSockDir} ${fdSockDir}" ];
      description = "Extra bwrap args appended after all built-in binds.";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    sandbox.systemConfig
    {
      # Hyperion uses split-lock instructions for timing-based anti-tamper; the kernel's
      # mitigation throttles each one with a #DB trap, skewing its checks until it kills the game.
      boot.kernel.sysctl."kernel.split_lock_mitigate" = 0;

      # process_vm_readv/writev against same-uid dumpable targets (the connect helper's fallback
      # path when the fd-passer is down) needs ptrace_may_access to pass without the target being a
      # descendant. unshareUser is false, so the sandbox's CAP_SYS_PTRACE grant is inert; relax the
      # host scope instead. The engine itself is reached through the root fd-passer, not this.
      boot.kernel.sysctl."kernel.yama.ptrace_scope" = lib.mkForce 0;

      # This kernel defaults to CONFIG_PROC_MEM_FORCE_PTRACE: /proc/pid/mem writes only get
      # FOLL_FORCE when the writer is actively ptracing the target. The helper can't ptrace Sober
      # (Hyperion already holds it as tracer), so its writes to the engine's read-only code pages
      # fail EIO. Restore the traditional behavior (FOLL_FORCE whenever the writer has ptrace access
      # rights, which the helper has via CAP_SYS_PTRACE). early_param, so no kernel rebuild; the
      # param itself is hidden from the nested app by the scrubbed /proc/cmdline (see scrubbedCmdline).
      boot.kernelParams = [ "proc_mem.force_override=always" ];

      # Needs config.rbw-fetch, so it stays in the module rather than the builder.
      systemd.services."pia-wg-gen-${cfg.ns}" = {
        requires = [ config.rbw-fetch.secrets.pia-creds.serviceName ];
        after = [ config.rbw-fetch.secrets.pia-creds.serviceName ];
      };

      systemd.services.noxira-fdpass = {
        description = "Scoped root fd-passer for the Noxira sandbox";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.python3}/bin/python3 ${fdPasser} ${fdSockDir}/sock";
          RuntimeDirectory = "noxira-fdpass";
          RuntimeDirectoryMode = "0755";
          Restart = "always";
          RestartSec = 2;
          # Root for /proc/<pid>/mem; drop everything else it does not need. It only needs to
          # traverse root-owned /proc/<pid> and open /proc/<pid>/mem past ptrace_may_access, so
          # bound the caps to those three and lock down the rest. (SystemCallFilter/MDWE are left
          # off deliberately: the input-validation holes are closed above, and a bad filter on this
          # load-bearing helper would break injection for little gain.)
          CapabilityBoundingSet = [ "CAP_SYS_PTRACE" "CAP_DAC_OVERRIDE" "CAP_DAC_READ_SEARCH" ];
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateNetwork = true;
          NoNewPrivileges = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          ProtectClock = true;
          LockPersonality = true;
          SystemCallArchitectures = "native";
        };
      };
    }
  ]);
}
