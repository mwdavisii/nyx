{ config, pkgs, lib, inputs, ... }:

# Shared family / kid desktop profile for prometheus.
#
# Curated subset of nyx.modules for family accounts on the Prometheus gaming
# PC: the same Hyprland Lua config as the adult account (shared monitors.lua,
# startup/options/binds/rules) with a small, kid-appropriate app set — kitty,
# Chrome, Firefox, and kmonad (hypr/startup.lua runs ~/.config/kmonad/selectKBD.sh
# at login, so every account needs the same keyboard remaps). Deliberately
# omitted: gnupg, git, all ai.* / dev.* /
# sdr.* modules, obs/streaming/discord/slack/signal/nextcloud, gaming.* (Steam
# and Lutris are pacman system packages on prometheus, shared by the system
# install) and anything touching secrets/agenix.
#
# Used by: system/arch/hosts/prometheus-family (flaked as prometheus-<name>).

{
  programs.home-manager.enable = true;
  programs.man.enable = true;
  manual.manpages.enable = true;

  home.packages = with pkgs; [ wl-clip-persist ];

  nyx.modules = {
    desktop = {
      hypr = {
        enable = true;
        gpuPackages = false; # Arch: GPU drivers come from pacman
        ttyLaunch = false; # SDDM handles graphical login on prometheus
        monitors = ../../config/.config/hypr/monitors.lua;
      };
      gtk = { enable = true; dconf.enable = false; };
      kanshi = {
        enable = true;
        config = ../../config/.config/kanshi/config;
      };
      # Same build as the admin account so the shared .kbd files behave identically.
      kmonad = {
        enable = true;
        package = inputs.kmonad.packages.${pkgs.stdenv.hostPlatform.system}.default;
      };
    };
    app = {
      kitty = { enable = true; package = null; }; # pacman-installed
      chrome = { enable = true; package = null; makeDefaultBrowser = true; };
      firefox.enable = true;
    };
    # ~/games -> /mnt/games so Steam can use the shared library from $HOME.
    gaming.sharedLibrary.enable = true;
    shell = {
      bash.enable = true;
      zsh.enable = true;
      starship.enable = true;
      fastfetch.enable = true;
      eza.enable = true;
      bat.enable = true;
      fzf.enable = true;
      jq.enable = true;
      xdg.enable = true;
      wal.enable = true; # wallpaper scripts call `wal`
      ambxstColorBridge.enable = true; # matches the ambxst/pywal theming
    };
  };

  # The hypr module enables swaync; prometheus disables it the same way
  # (ambxst owns notifications/theming on this host).
  services.swaync.enable = lib.mkForce false;
}
