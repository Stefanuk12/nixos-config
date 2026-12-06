{ lib, pkgs, ... }:

let
  # Relaunches via desktop entries, not /proc/<pid>/cmdline: PIDs point at .foo-wrapped binaries
  # (missing the wrapper's env), Electron internals, or store paths a rebuild replaced.
  # Saving stops once graphical-session.target leaves "active" so logout's half-closed state never
  # overwrites the last snapshot; the boot ID limits restore to logout/login within one boot.
  hyprSession = pkgs.writers.writePython3Bin "hypr-session"
    {
      flakeIgnore = [ "E501" ];
    }
    ''
      import configparser
      import json
      import os
      import re
      import signal
      import subprocess
      import sys
      import time

      HYPRCTL = "${lib.getExe' pkgs.hyprland "hyprctl"}"
      UWSM = "${lib.getExe pkgs.uwsm}"
      SYSTEMCTL = "${lib.getExe' pkgs.systemd "systemctl"}"

      STATE = os.path.join(
          os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")),
          "hypr-session",
          "session.json",
      )
      # In XDG_RUNTIME_DIR so it resets per login and a mid-session service restart skips restore.
      RESTORED = os.path.join(os.environ["XDG_RUNTIME_DIR"], "hypr-session-restored")
      SAVE_EVERY = 30
      PLACE_TIMEOUT = 45

      # Games, Vesktop (opened by hand), the VM viewer (its VM may not be running, or the dGPU may
      # be attached) and windows that only make sense mid-task.
      SKIP_CLASS = re.compile(r"^(steam_app_\d+|gamescope|looking-glass-client|xdg-desktop-portal.*|vesktop|)$")
      SKIP_TITLE = re.compile(r"^(Keybinds|FreeRDP:.*)$")
      # Started by workspace-one-layout; restore only repositions them.
      AUTOSTARTED = {"helium", "spotify", "thunderbird", "Beeper", "codium"}
      PER_WINDOW = {"com.mitchellh.ghostty"}


      def boot_id():
          with open("/proc/sys/kernel/random/boot_id") as handle:
              return handle.read().strip()


      def hypr(what):
          return json.loads(subprocess.check_output([HYPRCTL, "-j", what], text=True))


      def dispatch(*cmds):
          subprocess.run([HYPRCTL, "eval", "\n".join("hl.dispatch(%s)" % c for c in cmds)],
                         stdout=subprocess.DEVNULL, check=False)


      def session_active():
          out = subprocess.run([SYSTEMCTL, "--user", "is-active", "graphical-session.target"],
                               capture_output=True, text=True)
          return out.stdout.strip() == "active"


      def snapshot():
          windows = []
          for c in hypr("clients"):
              if not c.get("mapped") or SKIP_CLASS.match(c["class"]) or SKIP_TITLE.match(c["title"]):
                  continue
              ws = c["workspace"]
              windows.append({
                  "class": c["class"],
                  "workspace": ws["name"] if ws.get("id", -1) < 0 else str(ws["id"]),
                  "floating": c["floating"],
                  "at": c["at"],
                  "size": c["size"],
              })
          windows.sort(key=lambda w: (w["workspace"], w["at"][0], w["at"][1]))
          return windows


      def save(last):
          if not session_active():
              return last
          windows = snapshot()
          if windows == last:
              return last
          os.makedirs(os.path.dirname(STATE), exist_ok=True)
          tmp = STATE + ".tmp"
          with open(tmp, "w") as handle:
              json.dump({"boot": boot_id(), "windows": windows}, handle, indent=1)
          os.replace(tmp, STATE)
          return windows


      def desktop_entries():
          home = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
          dirs = [home] + os.environ.get("XDG_DATA_DIRS", "/run/current-system/sw/share").split(":")
          by_stem, by_wmclass = {}, {}
          for d in dirs:
              apps = os.path.join(d, "applications")
              if not os.path.isdir(apps):
                  continue
              for name in os.listdir(apps):
                  if not name.endswith(".desktop"):
                      continue
                  parser = configparser.ConfigParser(interpolation=None, strict=False)
                  try:
                      parser.read(os.path.join(apps, name), encoding="utf-8")
                      entry = parser["Desktop Entry"]
                  except (configparser.Error, KeyError, UnicodeDecodeError):
                      continue
                  if entry.get("NoDisplay") == "true" or entry.get("Hidden") == "true":
                      continue
                  by_stem.setdefault(name[:-8].lower(), name)
                  wm = entry.get("StartupWMClass")
                  if wm:
                      by_wmclass.setdefault(wm.lower(), name)
          return by_stem, by_wmclass


      def place(win, slot):
          sel = 'window = "address:%s"' % win["address"]
          cmds = ['hl.dsp.window.move({ workspace = %s, follow = false, %s })'
                  % (json.dumps(slot["workspace"]), sel)]
          if slot["floating"]:
              if not win["floating"]:
                  cmds.append('hl.dsp.window.float({ action = "enable", %s })' % sel)
              cmds.append("hl.dsp.window.resize({ x = %d, y = %d, %s })" % (slot["size"][0], slot["size"][1], sel))
              cmds.append("hl.dsp.window.move({ x = %d, y = %d, %s })" % (slot["at"][0], slot["at"][1], sel))
          dispatch(*cmds)


      def restore():
          try:
              with open(STATE) as handle:
                  state = json.load(handle)
          except (OSError, ValueError):
              return
          if not isinstance(state, dict) or state.get("boot") != boot_id():
              return
          saved = state["windows"]

          slots = {}
          for w in saved:
              slots.setdefault(w["class"], []).append(w)

          by_stem, by_wmclass = desktop_entries()
          for cls, wins in slots.items():
              if cls in AUTOSTARTED:
                  continue
              entry = by_stem.get(cls.lower()) or by_wmclass.get(cls.lower())
              if not entry:
                  print("hypr-session: no desktop entry for " + cls + ", not relaunched", file=sys.stderr)
                  continue
              for _ in range(len(wins) if cls in PER_WINDOW else 1):
                  subprocess.Popen([UWSM, "app", "--", entry], stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, start_new_session=True)

          handled = set()
          deadline = time.monotonic() + PLACE_TIMEOUT
          while any(slots.values()) and time.monotonic() < deadline:
              for c in hypr("clients"):
                  if c["address"] in handled or not c.get("mapped"):
                      continue
                  queue = slots.get(c["class"])
                  if queue:
                      handled.add(c["address"])
                      place(c, queue.pop(0))
              time.sleep(0.5)


      def main():
          signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
          if not os.path.exists(RESTORED):
              open(RESTORED, "w").close()
              restore()
          last = None
          while True:
              try:
                  last = save(last)
              except (subprocess.CalledProcessError, ValueError, OSError) as err:
                  print("hypr-session: " + str(err), file=sys.stderr)
              time.sleep(SAVE_EVERY)


      if __name__ == "__main__":
          main()
    '';
in
{
  home.packages = [ hyprSession ];

  systemd.user.services.hypr-session = {
    Unit = {
      Description = "Restore Hyprland windows at login and snapshot them while the session runs";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = lib.getExe hyprSession;
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
