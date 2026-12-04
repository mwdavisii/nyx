{
  inputs = {
    # Core
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nur.url = "github:nix-community/NUR";
    #hyprland
    hyprland.url = "git+https://github.com/hyprwm/Hyprland?submodules=1";
    #hyprland.url = "github:hyprwm/Hyprland/v0.38.1";
    hyprland-plugins = {
      url = "git+https://github.com/hyprwm/hyprland-plugins";
      inputs.hyprland.follows = "hyprland";
    };
    nixvim = {
      # Track main: it follows nixpkgs-unstable, matching our nixpkgs input.
      # Switch back to nixos-26.11 once that branch exists upstream.
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    #hardware
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    #Virtualizationb
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    kmonad = {
      url = "github:kmonad/kmonad?dir=nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Secrets
    agenix.url = "github:ryantm/agenix";
    secrets = {
      url = "git+ssh://git@github.com/mwdavisii/nix-secrets.git?rev=ffd9cdc8962a2f3f294903e582f014c1326fe3e8";
      flake = false;
    };
    # MacOS
    darwin = {
      url = "github:lnl7/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
    homebrew-bundle = {
      url = "github:homebrew/homebrew-bundle";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask ={
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };

    # WSL
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    #Droid
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/release-23.11";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # Other
    ytm-player.url = "github:peternaame-boop/ytm-player";
  };

  outputs = { self, ... }@inputs:
    with self.lib;
    let
      systems = [ "x86_64-linux" "x86_64-darwin" "aarch64-darwin" "aarch64-linux" ];
      foreachSystem = genAttrs systems;
      pkgsBySystem = foreachSystem (
        system:
        import inputs.nixpkgs {
          inherit system;
          config = import ./nix/config.nix;
          overlays = self.overlays."${system}";
        }
      );
    in
    rec {
      lib = import ./lib { inherit self inputs config; } // inputs.nixpkgs.lib;

      devShell = foreachSystem (system: import ./shell.nix { pkgs = pkgsBySystem."${system}"; });

      # Named dev shells: `nix develop .#<name>` from anywhere.
      # `default` mirrors devShell (the base tooling); `qmk` provides the QMK/Vial-QMK
      # firmware toolchain — ARM Cortex-M toolchain, QMK CLI, and RP2040 flashing helpers.
      devShells = foreachSystem (
        system:
        let
          pkgs = pkgsBySystem."${system}";
        in
        {
          default = import ./shell.nix { inherit pkgs; };
          qmk = pkgs.mkShell {
            name = "nyx-qmk";
            packages = with pkgs; [
              qmk
              gcc-arm-embedded
              dfu-util
              picotool
              # AVR toolchain, in case an old Pro Micro build ever comes through.
              avrdude
              pkgsCross.avr.buildPackages.gcc
              # udisksctl for command-line mounting of the RPI-RP2 bootloader volume.
              udisks
            ];
            shellHook = ''
              # Point QMK at ~/code/keyboards/vial-qmk if it exists, but don't
              # invent a directory — the user might have the tree elsewhere.
              if [ -d "$HOME/code/keyboards/vial-qmk" ]; then
                export QMK_HOME="$HOME/code/keyboards/vial-qmk"
                echo "QMK_HOME=$QMK_HOME"
              else
                echo "note: $HOME/code/keyboards/vial-qmk not found — set QMK_HOME manually or clone vial-kb/vial-qmk there."
              fi
              echo "qmk devShell ready. Try: qmk compile -kb sofle_choc -km vial"
            '';
          };
        }
      );

      legacyPackages = pkgsBySystem;
      packages = foreachSystem (system: import ./nix/pkgs self system);
      overlay = foreachSystem (system: _final: _prev: self.packages."${system}");
      overlays = foreachSystem (
        system: with inputs; let
          ovs = attrValues (import ./nix/overlays self);
        in
        [
          (self.overlay."${system}")
          (nur.overlays.default)
          # (_:_: { inherit (eww.packages."${system}") eww; })
        ] ++ ovs
      );

      nixOnDroidConfigurations = mapAttrs' mkNixOnDroidConfiguration {
        nix-on-droid = { user = "droid"; };
        default = { user = "droid"; };
      };
      homeConfigurations =
        (mapAttrs' lib.mkStandaloneLinuxConfiguration {
          L242731 = {
            user = "mdavis67";
            system = "x86_64-linux";
          };
          # Family gaming PC (Arch + standalone home-manager) — Hyprland + ambxst.
          # SDDM provides the graphical multi-user login; Steam lives here.
          # setup/arch/02-install-packages.sh installs/enables SDDM and
          # force-enables gaming packages on this host. Family accounts
          # are plain Arch users created manually with useradd/passwd.
          prometheus = {
            user = "mwdavisii";
            system = "x86_64-linux";
          };
          # Family accounts on prometheus. Each gets the same Hyprland config
          # as the adult account via the shared family-desktop profile
          # (home/shared/profiles/family-desktop.nix). Activated by the admin
          # account with ./family-switch.sh — the kids cannot read this repo
          # (their /home/mwdavisii is 0700) and have no home-manager on PATH.
          prometheus-mwdavisiii = {
            user = "mwdavisiii";
            config = "prometheus-family";
            system = "x86_64-linux";
          };
          prometheus-henry = {
            user = "henry";
            config = "prometheus-family";
            system = "x86_64-linux";
          };
          aether = {
            user = "mwdavisii";
            system = "x86_64-linux";
          };
          castor = {
            user = "mwdavisii";
            system = "aarch64-linux";
            hostsDir = ./system/dgx/hosts;
          };
          pollux = {
            user = "mwdavisii";
            system = "aarch64-linux";
            hostsDir = ./system/dgx/hosts;
          };
        })
        // (mapAttrs' lib.mkStandaloneDarwinConfiguration {
          hestia = { user = "mwdavisii"; system = "aarch64-darwin"; };
        });
      darwinConfigurations = mapAttrs' mkNixSystemConfiguration {
        mwdavis-workm1 = { system = "aarch64-darwin"; user = "mwdavisii"; buildTarget = "darwin"; }; #macbook
        L241729 = { hostname = "L241729"; system = "aarch64-darwin"; user = "mdavis67"; buildTarget = "darwin"; };
        EU-L260076 = { hostname = "EU-L260076"; system = "aarch64-darwin"; user = "mdavis67"; buildTarget = "darwin"; };
      };

      nixosConfigurations = mapAttrs' mkNixSystemConfiguration {
        ares = { user = "nixos"; hostname = "ares"; buildTarget = "nixos"; }; #WSL
        hephaestus = { hostname = "hephaestus"; user = "mwdavisii"; buildTarget = "nixos"; }; #home machine
        livecd = { hostname = "worklt"; user = "mwdavisii"; buildTarget = "iso"; }; #nix build .#nixosConfigurations.livecd.config.system.build.isoImage
        nixos = { user = "nixos"; hostname = "nixos"; buildTarget = "nixos"; }; #WSL
        virtualbox = { hostname = "virtualBoxOVA"; user = "mwdavisii"; buildTarget = "vm"; }; #nix build .#nixosConfigurations.virtualbox.config.system.build.isoImage
        #L242731 = { hostname = "L242731"; system = "x86_64-linux"; user = "mdavis67"; buildTarget = "nixos"; }; #work dell, nixos
        hydra = { hostname = "hydra"; system = "x86_64-linux"; user = "mwdavisii"; buildTarget = "nixos"; }; #HP Proddesk 400 G6
      };

      top =
        let
          livecd = (builtins.attrNames inputs.self.nixosConfigurations)
            #(attr: inputs.self.nixosConfigurations.${attr}.config.system.build.isoImage);
            (attr: inputs.self.nixosConfigurations.${attr}.livecd.config.formats.iso);
          droidtop = genAttrs
            (builtins.attrNames inputs.self.nixOnDroidConfigurations)
            (attr: inputs.self.nixOnDroidConfigurations.${attr}.config.system.build.toplevel);
          nixtop = genAttrs
            (builtins.attrNames inputs.self.nixosConfigurations)
            (attr: inputs.self.nixosConfigurations.${attr}.config.system.build.toplevel);
          hometop = genAttrs
            (builtins.attrNames inputs.self.homeConfigurations)
            (attr: inputs.self.homeConfigurations.${attr}.activationPackage);
          darwintop = genAttrs
            (builtins.attrNames inputs.self.darwinConfigurations)
            (attr: inputs.self.darwinConfigurations.${attr}.system);
          vmtop = genAttrs
            (builtins.attrNames inputs.self.nixosConfigurations)
            (attr: inputs.self.nixosConfigurations.${attr}.config.system.build.toplevel);
        in
        droidtop // nixtop // hometop // darwintop // vmtop;
    };
}
