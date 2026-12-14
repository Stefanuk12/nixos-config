{ pkgs, lib, ... }:

let
  winapps = pkgs.winapps;
in
{
  home.packages = [
    winapps
    pkgs.freerdp
  ];

  xdg.configFile."winapps/winapps.conf".source = ./winapps.conf;
  xdg.configFile."winapps/askpass" = {
    executable = true;
    text = ''
      #!${pkgs.runtimeShell}
      f="$HOME/.config/winapps/password"
      if [ ! -s "$f" ]; then
        echo "winapps: put the Windows password in $f" >&2
        ${pkgs.libnotify}/bin/notify-send --icon=dialog-error WinApps "Put the Windows password in $f"
        exit 1
      fi
      exec ${pkgs.coreutils}/bin/cat "$f"
    '';
  };
  home.activation.winappsShare = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.coreutils}/bin/install -d -m 700 "$HOME/WinApps"
  '';

  # winapps-setup bakes its store path into the launchers it writes.
  home.activation.winappsLaunchers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for f in "$HOME"/.local/bin/* "$HOME"/.local/share/applications/*.desktop; do
      [ -f "$f" ] && ${pkgs.gnugrep}/bin/grep -q -- '-winapps-[^/]*/bin/winapps' "$f" || continue
      run ${pkgs.gnused}/bin/sed -i -E 's|/nix/store/[^/ ]+-winapps-[^/]+/bin/winapps|${winapps}/bin/winapps|g' "$f"
    done
  '';
}
