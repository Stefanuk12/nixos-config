{ lib, pkgs, ... }:

let
  # netsock: for games whose multiplayer runs on SteamNetworkingSockets.
  games = {
    valheim = {
      appId = 892970;
      dir = "Games/Valheim";
      exe = "valheim.x86_64";
      netsock = true;
    };
  };

  # Only the FakeAppIds spoof, no launcher or shortcut. Online-Fix's SteamFix registers its
  # RealAppId with Steam, so a hand-made Online-Fix shortcut needs its entry here too.
  ownedFake = {
    quickdrive = 5643690;
    potato-please = 5266240;
    meltdown-crew = 4824220;
  };

  titleOf = g: baseNameOf g.dir;
  appIds = lib.mapAttrsToList (_: g: g.appId) games;

  # Patches steamclient's "Cert is not authorized for appid <real>, only 480" rejection of the
  # FakeAppIds Spacewar relay cert. Never use on a game with anti-cheat.
  netsock = pkgs.stdenv.mkDerivation {
    pname = "steamnetsock-patch";
    version = "0-unstable-2026-11-24";
    src = pkgs.fetchFromGitHub {
      owner = "yesyes0649";
      repo = "steamnetsock-patch";
      rev = "debc68203bee5bad0f8740a7aefa0e988b951d8d";
      hash = "sha256-77jQSgMaalItdf50dT1ASTmRUae+K/2D99ASd8Lgwg0=";
    };
    buildPhase = "$CC -O3 -shared -fPIC -o netsock.so steamclient_audit.c -ldl";
    installPhase = "install -Dm755 netsock.so $out/lib/netsock.so";
  };

  # Expanded by the shell at launch, so Steam's launch options survive a rebuild unchanged.
  netsockPath = "$HOME/.config/SLSsteam/tools/netsock/netsock.so";

  envOf =
    g:
    lib.optional (g.netsock or false) "LD_AUDIT=${netsockPath}"
    ++ [
      "SteamAppId=${toString g.appId}"
      "SteamGameId=${toString g.appId}"
    ];

  # Must run inside Steam's bwrap sandbox: SLSsteam reads /proc/<pid>/{exe,environ} for
  # FakeAppIds, which is unreadable from outside that user namespace.
  mkLauncher =
    name: g:
    pkgs.writeShellScriptBin name ''
      client="$HOME/.steam/root/ubuntu12_32/steam-runtime/amd64/usr/bin/steam-runtime-launch-client"
      tries=0

      # Also the readiness probe: the service only answers once the client is fully up.
      until "$client" --alongside-steam -- true >/dev/null 2>&1; do
        if [ "$tries" -eq 0 ]; then
          ${lib.getExe pkgs.libnotify} "${titleOf g}" "Starting Steam first"
          # Its own unit, else it shares this launcher's transient one and dies with the game.
          systemd-run --user --collect --unit=steam steam -silent
        elif [ "$tries" -gt 60 ]; then
          ${lib.getExe pkgs.libnotify} "${titleOf g}" "Steam's launcher service never came up"
          exit 1
        fi
        tries=$((tries + 1))
        sleep 1
      done

      exec "$client" --alongside-steam \
        --directory="$HOME/${g.dir}" \
        ${lib.concatMapStringsSep " " (e: "--env=${e}") (envOf g)} \
        -- ./${g.exe} "$@"
    '';

  gamesJson = (pkgs.formats.json { }).generate "sls-games.json" (
    lib.mapAttrsToList (_: g: {
      inherit (g) appId dir;
      launchOptions = lib.concatStringsSep " " (envOf g) + " %command%";
    }) games
  );

  # Grid art is copied from Steam's cache, populated once AdditionalApps lists the app.
  sls-shortcuts = pkgs.writers.writePython3Bin "sls-shortcuts" {
    libraries = [ pkgs.python3Packages.vdf ];
    flakeIgnore = [ "E401" "E501" ];
  } ''
    import glob, json, os, shutil, subprocess, sys, time
    import vdf

    MAGICK = "${pkgs.imagemagick}/bin/magick"
    PGREP = "${pkgs.procps}/bin/pgrep"
    HOME = os.path.expanduser("~")

    ASSETS = {
        "library_header.jpg": ".jpg",
        "library_capsule.jpg": "p.jpg",
        "library_hero.jpg": "_hero.jpg",
        "logo.png": "_logo.png",
    }


    def steam_running():
        return subprocess.run([PGREP, "-x", "steam"], capture_output=True).returncode == 0


    def wait_for_steam_gone(timeout=12 * 3600, stable=8):
        """Resets whenever Steam reappears, so a restart does not abandon the patch."""
        deadline = time.time() + timeout
        gone = None
        while time.time() < deadline:
            if steam_running():
                gone = None
                time.sleep(3)
                continue
            if gone is None:
                gone = time.time()
            elif time.time() - gone >= stable:
                return True
            time.sleep(1)
        return False


    def cache(app_id):
        return HOME + "/.local/share/Steam/appcache/librarycache/" + str(app_id)


    def install(app_id, grid, sid):
        for name, suffix in ASSETS.items():
            hits = glob.glob(cache(app_id) + "/*/" + name)
            if hits:
                shutil.copyfile(hits[0], grid + "/" + str(sid) + suffix)

        # The shortcut icon only renders reliably from a png.
        icons = [p for p in glob.glob(cache(app_id) + "/*.jpg") if os.path.getsize(p) < 65536]
        out = grid + "/" + str(sid) + "_icon.png"
        if icons:
            subprocess.run([MAGICK, icons[0], out], check=False)
        return out if os.path.exists(out) else None


    def shortcut_files():
        return glob.glob(HOME + "/.steam/steam/userdata/*/config/shortcuts.vdf")


    def sync(games):
        """Copies artwork and returns the fields each shortcut still needs changed."""
        wanted = {}
        for f in shortcut_files():
            grid = os.path.join(os.path.dirname(f), "grid")
            os.makedirs(grid, exist_ok=True)
            for key, e in vdf.binary_load(open(f, "rb")).get("shortcuts", {}).items():
                for g in games:
                    if HOME + "/" + g["dir"] + "/" not in str(e.get("Exe", "")):
                        continue
                    fields = {"LaunchOptions": g["launchOptions"]}
                    icon = install(g["appId"], grid, e["appid"] & 0xFFFFFFFF)
                    if icon:
                        fields["icon"] = icon
                    diff = {k: v for k, v in fields.items() if e.get(k) != v}
                    if diff:
                        wanted.setdefault(f, {})[key] = diff
        return wanted


    def apply(wanted):
        for f, entries in wanted.items():
            d = vdf.binary_load(open(f, "rb"))
            for key, fields in entries.items():
                if key in d.get("shortcuts", {}):
                    d["shortcuts"][key].update(fields)
            shutil.copy2(f, f + ".bak")
            open(f, "wb").write(vdf.binary_dumps(d))
            print("patched " + f)


    def main():
        games = json.loads(open("${gamesJson}").read())
        wanted = sync(games)
        if not wanted:
            print("Shortcuts already current.")
            return

        # Steam rewrites shortcuts.vdf from memory on exit, so write (and re-read) after that.
        if steam_running():
            if "--wait" not in sys.argv:
                print("Steam is running - shortcut changes deferred until it exits.")
                return
            if not wait_for_steam_gone():
                print("Timed out waiting for Steam to exit.")
                return
        apply(wanted)


    if __name__ == "__main__":
        main()
  '';

  # Not upstream's HM module: it's out of sync with the binary (missing keys, offers dropped ones).
  slsConfig = {
    # Spacewar (480) so networking reaches Online-Fix peers; don't run two apps under one fake id at once.
    AdditionalApps = appIds;
    FakeAppIds = lib.listToAttrs (
      map (id: lib.nameValuePair (toString id) 480) (appIds ++ lib.attrValues ownedFake)
    );

    API = false;
    AppIds = [ ];
    AppTokens = { };
    CDKeys = { };
    DenuvoGames = { };
    DepotBlacklist = [ ];
    DisableCloud = true;
    DisableFamilyShareLock = true;
    DisableUpdates = true;
    DlcData = { };
    DumpClientInterfaces = false;
    ExtendedLogging = false;
    FakeEmail = "";
    FakeName = "";
    FakeOffline = [ ];
    FakeWalletBalance = 0;
    GameTitles = { };
    IdleStatus = {
      AppId = 0;
      Title = "";
    };
    LaunchOptions = { };
    LogLevels = 255;
    ManifestIds = { };
    MaxSchemaTries = 10;
    NotifyInit = true;
    Plugins = false;
    SafeMode = false;
    SmartTickets = 1;
    SteamIdOverride = { };
    SubscriptionTimestamps = { };
    UseWhitelist = false;
    WarnHashMissmatch = false;
  };
in
{
  xdg.configFile."SLSsteam/config.yaml".source =
    (pkgs.formats.yaml { }).generate "config.yaml" slsConfig;

  xdg.configFile."SLSsteam/tools/netsock/netsock.so".source = "${netsock}/lib/netsock.so";

  home.packages = lib.mapAttrsToList mkLauncher games ++ [ sls-shortcuts ];

  # Not oneshot: it can wait hours for Steam to exit, and a switch blocks on oneshots.
  systemd.user.services.sls-shortcuts = {
    Unit.Description = "Apply launch options and artwork to the SLSsteam games' Steam shortcuts";
    Service = {
      Type = "simple";
      ExecStart = "${lib.getExe sls-shortcuts} --wait";
    };
    Install.WantedBy = [ "default.target" ];
  };

  xdg.desktopEntries = lib.mapAttrs (name: g: {
    name = titleOf g;
    exec = name;
    icon = "steam";
    terminal = false;
    categories = [ "Game" ];
  }) games;
}
