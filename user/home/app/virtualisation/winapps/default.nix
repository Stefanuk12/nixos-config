{ inputs, pkgs, lib, ... }:

let
  # On a bridge `ip neigh` often lacks the guest until the host talks to it, so ping-sweep the
  # subnet before declaring Windows unreachable.
  winapps = inputs.winapps.packages.${pkgs.stdenv.hostPlatform.system}.winapps.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace bin/winapps --replace-fail \
        '    ip neigh show | grep -F -- "$VM_MAC" |' \
        '    if ! ip -4 neigh show | grep -qiF -- "$VM_MAC"; then
        local VM_BRIDGE="" HOST_NET=""
        VM_BRIDGE=$(virsh domiflist "$VM_NAME" | awk -v mac="$VM_MAC" "tolower(\$5) == tolower(mac) { print \$3 }")
        for HOST_NET in $(ip -4 -o addr show dev "''${VM_BRIDGE:-br0}" scope global | awk "{ split(\$4, a, \".\"); print a[1] \".\" a[2] \".\" a[3] }"); do
            for i in $(seq 1 254); do ${pkgs.iputils}/bin/ping -c1 -W1 -q "$HOST_NET.$i" &>/dev/null & done
        done
        wait
    fi
    ip -4 neigh show | grep -iF -- "$VM_MAC" |'
    '';
  });
in
{
  home.packages = [
    winapps
    pkgs.freerdp
  ];

  home.file.".config/winapps/winapps.conf".source = ./winapps.conf;

  # winapps-setup bakes its store path into the launchers it writes.
  home.activation.winappsLaunchers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for f in "$HOME"/.local/bin/* "$HOME"/.local/share/applications/*.desktop; do
      [ -f "$f" ] && ${pkgs.gnugrep}/bin/grep -q -- '-winapps-[^/]*/bin/winapps' "$f" || continue
      run ${pkgs.gnused}/bin/sed -i -E 's|/nix/store/[^/ ]+-winapps-[^/]+/bin/winapps|${winapps}/bin/winapps|g' "$f"
    done
  '';
}
