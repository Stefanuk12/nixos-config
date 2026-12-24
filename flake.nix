{
  description = "yo mother";

  inputs = {
    # nixpkgs is left undeclared; it resolves through the flake registry.
    nixos-hardware.url = "github:nixos/nixos-hardware/master";

    noctalia.url = "github:noctalia-dev/noctalia";
    noctalia.inputs.nixpkgs.follows = "nixpkgs";
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
    noctalia-greeter.inputs.nixpkgs.follows = "nixpkgs";
    luciole.url = "github:noctalia-dev/luciole";
    luciole.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    Neve.url = "github:redyf/Neve";

    nix-colors.url = "github:misterio77/nix-colors";

    nixos-facter-modules.url = "github:numtide/nixos-facter-modules";
    # Local checkout for testing; upstream is github:Stefanuk12/BarelyMetal/update
    barely-metal.url = "path:/home/stefan/Documents/Backup/GitHub/BarelyMetal";
    barely-metal.inputs.nixpkgs.follows = "nixpkgs";
    nixvirt.url = "github:AshleyYakeley/NixVirt";
    nixvirt.inputs.nixpkgs.follows = "nixpkgs";
    osx-kvm.url = "./packages/osx-kvm";
    osx-kvm.inputs.nixpkgs.follows = "nixpkgs";

    # Root has no GitHub key, so rb-home evaluates as stefan (--sudo) to fetch this.
    private.url = "git+ssh://git@github.com/Stefanuk12/private-nixos-config";

    lanzaboote.url = "github:nix-community/lanzaboote/v1.1.0";
    lanzaboote.inputs.nixpkgs.follows = "nixpkgs";

    nix-minecraft.url = "github:Infinidoge/nix-minecraft";
    nix-minecraft.inputs.nixpkgs.follows = "nixpkgs";

    pia-confinement.url = "./packages/pia-confinement";
    pia-confinement.inputs.nixpkgs.follows = "nixpkgs";

    rbw-fetch.url = "./packages/rbw-fetch";
    rbw-fetch.inputs.nixpkgs.follows = "nixpkgs";

    # Not in nixpkgs yet (PR pending).
    helium.url = "github:oxcl/nix-flake-helium-browser";
    helium.inputs.nixpkgs.follows = "nixpkgs";

    # Fork that serves Proton's CAPTCHA locally; stock hydroxide just errors out on 9001.
    hydroxide-jahroots = {
      url = "github:Jahroots/hydroxide/60a7c7e846afcf49743ae28afd6692d82a3db8fc";
      flake = false;
    };

    # spicetify itself can't patch a read-only store path.
    spicetify-nix.url = "github:Gerg-L/spicetify-nix";
    spicetify-nix.inputs.nixpkgs.follows = "nixpkgs";
    nixcord.url = "github:4evy/nixcord";
    nixcord.inputs.nixpkgs.follows = "nixpkgs";

    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    ancs4linux.url = "./packages/ancs4linux";
    ancs4linux.inputs.nixpkgs.follows = "nixpkgs";
    claude-desktop.url = "github:aaddrick/claude-desktop-debian/f043c9bf406bfcb0133367eaa555a0ec6c54ad14";
    winapps.url = "github:winapps-org/winapps";
    winapps.inputs.nixpkgs.follows = "nixpkgs";

    nix-reshade.url = "github:LovingMelody/nix-reshade";
    nix-reshade.inputs.nixpkgs.follows = "nixpkgs";
    dbd-tools.url = "./packages/dbd-tools";
    dbd-tools.inputs.nixpkgs.follows = "nixpkgs";
    steam-launch-options.url = "./packages/steam-launch-options";
    steam-launch-options.inputs.nixpkgs.follows = "nixpkgs";
    osu-collect.url = "./packages/osu-collect";
    osu-collect.inputs.nixpkgs.follows = "nixpkgs";
    psvr2-toolkit.url = "./packages/psvr2-toolkit";
    psvr2-toolkit.inputs.nixpkgs.follows = "nixpkgs";
    sls-steam.url = "github:AceSLS/SLSsteam";
    sls-steam.inputs.nixpkgs.follows = "nixpkgs";
    jackbox-megapicker-patcher.url = "github:Stefanuk12/jackbox_megapicker_patcher";
    jackbox-megapicker-patcher.inputs.nixpkgs.follows = "nixpkgs";
    omp-nix.url = "github:yuxqiu/omp-nix";
    omp-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      claude-desktop,
      ...
    }@inputs:
    let
      lib = nixpkgs.lib;
      homeOverlays = [
        inputs.noctalia.overlays.default
        inputs.helium.overlays.default
        inputs.omp-nix.overlays.default
        # Helium's native translate (0.13.4.1) is macOS-only; drop once it reaches Linux. Baked in
        # so exec-once and the .desktop entry resolve the same store path; the flags must match
        # user/home/app/browser/helium.nix. Chrome-branded 137+ removed --load-extension, unbranded
        # chromium didn't; check that first if the extension stops appearing.
        (final: prev: {
          helium-autotranslate = final.callPackage ./packages/helium-autotranslate { };
          helium = prev.helium.override {
            flags = [ "--load-extension=${final.helium-autotranslate}" ];
          };
        })
        # rbw with WebAuthn 2FA (doy/rbw PR #334); drop once merged into nixpkgs.
        (final: prev: {
          rbw = final.callPackage ./packages/rbw-webauthn { };
        })
        (final: _prev: {
          way-secure = final.callPackage ./packages/way-secure { };
          wl-output-scrub = final.callPackage ./packages/wl-output-scrub { };
        })
        # 2.1.354 adds Opus 5.6; drop once nixpkgs claude-code reaches it.
        (final: prev: {
          claude-code = prev.claude-code.override {
            manifest = final.lib.importJSON ./packages/claude-code/manifest.zst.json;
          };
        })
        (final: _prev: {
          thunderbird-simplelogin = final.callPackage ./packages/thunderbird-simplelogin { };
        })
        (final: _prev: {
          nuvio = final.callPackage ./packages/nuvio { };
        })
        (final: _prev: {
          spotify-local-flac = final.callPackage ./packages/spotify-local-flac { };
        })
        (final: _prev: {
          omnipacker = final.callPackage ./packages/omnipacker { };
        })
        # Share only ~/WinApps (not $HOME) and ping-sweep the bridge for the guest; drop once upstream has both.
        (final: _prev: {
          winapps = inputs.winapps.packages.${final.stdenv.hostPlatform.system}.winapps.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./packages/winapps-dedicated-share.patch ];
            postPatch = (old.postPatch or "") + ''
              substituteInPlace bin/winapps --replace-fail \
                '    ip neigh show | grep -F -- "$VM_MAC" |' \
                '    if ! ip -4 neigh show | grep -qiF -- "$VM_MAC"; then
                      local VM_BRIDGE="" HOST_NET=""
                      VM_BRIDGE=$(virsh domiflist "$VM_NAME" | awk -v mac="$VM_MAC" "tolower(\$5) == tolower(mac) { print \$3 }")
                      for HOST_NET in $(ip -4 -o addr show dev "''${VM_BRIDGE:-br0}" scope global | awk "{ split(\$4, a, \".\"); print a[1] \".\" a[2] \".\" a[3] }"); do
                          for i in $(seq 1 254); do ${final.iputils}/bin/ping -c1 -W1 -q "$HOST_NET.$i" &>/dev/null & done
                      done
                      wait
                  fi
                  ip -4 neigh show | grep -iF -- "$VM_MAC" |'
            '';
          });
        })
        # nixpkgs monado (25.1.0) has no psvr2 driver; drop once one lands with working Sense controllers.
        (final: _prev: {
          monado-psvr2 = final.callPackage ./packages/monado-psvr2 { };
        })
        # xdph leaks the dmabuf format-table fd, so screen sharing hits EMFILE after ~a day.
        # Drop once fixed upstream; still missing in 1.5.0.
        (final: prev: {
          xdg-desktop-portal-hyprland = prev.xdg-desktop-portal-hyprland.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./packages/xdph-format-table-fd.patch ];
          });
        })
        # qtmultimedia uses a null pa_context after PulseAudio disconnects, aborting Qt apps' media
        # preview. Drop once the null guard lands upstream; still missing in 6.12.0.
        # Not pkgs.qt6: overrideScope drops the `override` that python-packages calls on it.
        (final: prev: {
          qt6Packages = prev.qt6Packages.overrideScope (_: qprev: {
            qtmultimedia = qprev.qtmultimedia.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./packages/qtmultimedia-pulse-null-context.patch ];
            });
          });
        })
        # AutoVirt's AMD-v11.0.3.patch (HazedHV/AutoVirt) has an nvme hunk that fails on 11.1.0.
        # Hold until BarelyMetal moves the nvme spoof onto 11.1's native `model=` param; the tasn1
        # patch is 11.1-only.
        (final: prev: {
          qemu = prev.qemu.overrideAttrs (old: rec {
            version = "11.0.3";
            src = final.fetchurl {
              url = "https://download.qemu.org/qemu-${version}.tar.xz";
              hash = "sha256-2l/P/DJ2KCBWi4KO1DCnKIZNNNULbS8wNYWXdgy7BSM=";
            };
            patches = builtins.filter (
              p: !(final.lib.hasSuffix "fix-tls-tests-without-tasn1.patch" (toString p))
            ) (old.patches or [ ]);
          });
        })
        # nixpkgs is still on 3.69.0; drop once it reaches 3.70.1.
        (final: prev: {
          losslesscut-bin = final.callPackage "${prev.path}/pkgs/by-name/lo/losslesscut-bin/build-from-appimage.nix" {
            pname = "losslesscut";
            version = "3.70.1";
            hash = "sha256-BMh8l/85gLjrtqYvA5QgQjLnOn3/ieqG70m+PDcrCEI=";
            metaCommon = prev.losslesscut-bin.meta;
          };
        })
        # Recompute vendorHash when bumping hydroxide-jahroots.
        (final: prev: {
          hydroxide = prev.buildGoModule {
            pname = "hydroxide";
            version = "0-unstable-jahroots";
            src = inputs.hydroxide-jahroots;
            vendorHash = "sha256-BIHvURCgqEzhl4NsVB7vBwLqMPxkM3CQgHmIcSTdOE4=";
            subPackages = [ "cmd/hydroxide" ];
            meta = prev.hydroxide.meta;
          };
        })
      ];
    in
    {
      nixosConfigurations = {
        home = lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            ./hosts/home/configuration.nix
            ./secrets
            {
              nixpkgs.pkgs = import nixpkgs {
                system = "x86_64-linux";
                config.allowUnfree = true;
                overlays = homeOverlays;
              };
            }
          ];
          specialArgs = {
            inherit inputs;
            hostName = "home";
          };
        };
        vps = lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            ./hosts/vps/configuration.nix
            ./secrets
          ];
          specialArgs = {
            inherit inputs;
            hostName = "vps";
          };
        };
      };
      homeConfigurations = {
        "stefan@home" = home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config.allowUnfree = true;
            overlays = [ claude-desktop.overlays.default ] ++ homeOverlays;
          };
          modules = [
            ./hosts/home/home.nix
          ];
          extraSpecialArgs = {
            inherit inputs;
            hostName = "home";
            username = "stefan";
          };
        };
        "stefan@vps" = home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages."x86_64-linux";
          modules = [
            ./hosts/vps/home.nix
          ];
          extraSpecialArgs = {
            inherit inputs;
            hostName = "vps";
            username = "stefan";
          };
        };
      };
    };
}
