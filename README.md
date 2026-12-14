# nixos-config

Welcome to my NixOS config!
This is my personal configuration, and (with some tinkering), you can get your system to work identically to mine.

My initial motiviations to switch to Linux is the ability to spin up KVMs.
Therefore, there is a heavy focus on (stealthy) virtualisation in this configuration.

## Home Features

I also store my configuration for my personal server here too.
However, that will not be documented in this README, since it's for me.

### Desktop

- [x] [Wayland](https://wayland.freedesktop.org/)
- [x] [Hyprland](https://hyprland.org/)
  - [x] [Hypridle](https://wiki.hyprland.org/Hypr-Ecosystem/hypridle/) (bugged)
  - [ ] [Hyprlock](https://wiki.hyprland.org/Hypr-Ecosystem/hyprlock/) (having issues i think)
- [ ] Theme: [HyDE](https://hydeproject.pages.dev/)
- [x] Notifications: [Fnott](https://github.com/nix-community/home-manager/blob/master/modules/services/fnott.nix)
- [x] App Launcher: [Fuzzel](https://codeberg.org/dnkl/fuzzel)
- [x] Taskbar: [Waybar](https://github.com/Alexays/Waybar)
- [x] Screenshots: [Grimblast](https://github.com/NixOS/nixpkgs/blob/nixos-23.11/pkgs/by-name/gr/grimblast/package.nix)

### System

- [x] 🔒 Secure Boot via [lanzaboote](https://github.com/nix-community/lanzaboote/v0.3.0)

#### Virtualisation

> [!WARNING]
> In the configuration, there is a lot of computer-specific configuration like my CPU pinning
> and `facter.json`/`probe.json`.

For clipboard/file sync, I am also using [KDE Connect](https://kdeconnect.kde.org/download.html) since it's less suspicious than spice-tools.
Furthermore, install the OpenSSH Server optional feature on Windows to get SFTP + `sshfs`

- [x] Stealthy Windows KVM with patches
  - [x] [AutoVirt](https://hydeproject.pages.dev/) integration via [BarelyMetal](https://github.com/Dreaming-Codes/BarelyMetal)
    - [x] QEMU patches
    - [x] EDK2 patches
    - [x] Kernel patches (disabled)
    - [x] Looking Glass 
  - [x] GPU Passthrough
- [ ] MacOS KVM

`win11-base-new` is a frozen base: GPU passthrough and evdev, no virtual display or
Looking Glass. Its disk `win11-base-new-compressed.qcow2` is `chattr +i` and a libvirt
hook refuses to start it; run `chattr -i` before moving or deleting it. The
pre-compression disk, NVRAM, TPM state and BitLocker recovery key are in
`/var/lib/libvirt/images/backups/win11-base-new-20261209T164013Z/`.

`win11-base-new-lg` is a second frozen base, an overlay on the first with Looking Glass
B7 and its own NVRAM, TPM state, MAC and SSH host keys. Its disk
`win11-base-new-lg-compressed.qcow2` is also `chattr +i`.

`win11-rblx-ext` and `win11-rblx-2` are writable overlays on `win11-base-new-lg`, each started
from copies of its NVRAM and TPM state. They share CPU pinning, the dGPU and `/dev/kvmfr0` with
the other gaming VMs, so run only one at a time; their 8 GiB of hugepages may also need
`win11-office` shut down.

Each of these VMs has its own host-side PIA tunnel; internet and DNS stop when the
tunnel is down, IPv6 is disabled, and the guest can only reach the host ports listed in
its `hostPortRanges`:

| VM | Tunnel | Guest address |
|---|---|---|
| `win11-rblx-ext` | `extvpn` | `192.168.16.10` |
| `win11-rblx-2` | `r2vpn` | `192.168.22.10` |
| `win11-base-new` | `basevpn` | `192.168.18.10` |
| `win11-base-new-lg` | `lgvpn` | `192.168.20.10` |

A frozen base's tunnel is only created while it is unfrozen (`frozen = false`) for
maintenance.

To give another VM its own tunnel, merge this attribute set into its VM file's
result with `//`. Use an unused subnet pair and a tunnel name of at most seven characters:

```nix
{
  vpnNetworks.office = {
    subnetId = 24;
    region = "uk";
  };
}
```

This reserves `192.168.24.0/24` for the guest and `192.168.25.0/24` for transit.
     
### Development applications

- [x] Visual Studio Code ([VSCodium](https://vscodium.com/))
- [x] Neovim based upon [Neve](https://github.com/redyf/Neve)
- [x] Terminal: [alacritty](https://github.com/NixOS/nixpkgs/blob/nixos-23.11/pkgs/applications/terminal-emulators/alacritty/default.nix)

### Other applications

Some other notable applications, I will not include them all.

- [x] Secret Manager: [sops](https://github.com/Mic92/sops-nix)
- [x] Password dmenu: [Bitwardewn Menu](https://github.com/NixOS/nixpkgs/blob/nixos-23.11/pkgs/applications/misc/bitwarden-menu)
- [x] [Vesktop](https://mynixos.com/home-manager/options/programs.vesktop.vencord) 
- [x] [Helium](https://github.com/oxcl/nix-flake-helium-browser)
- [x] [KDE Connect](https://wiki.nixos.org/wiki/KDE_Connect)