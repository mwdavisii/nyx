{ config, lib, pkgs, inputs, ... }:
with lib;
let
  cfg = config.nyx.modules.desktop.hypr;
  km_ka_restart = pkgs.writeShellScriptBin "km_ka_restart" ''
    killall -q -9 -r kmonad
    killall -q -9 -r kanshi
    sleep .5
    nohup kanshi &
    nohup ~/.config/kmonad/selectKBD.sh &
  '';
  show_desktop = pkgs.writeShellScriptBin "show_desktop" ''
    STATE_FILE="/tmp/hypr_show_desktop_$(hyprctl activeworkspace -j | ${pkgs.jq}/bin/jq -r '.id')"
    if [ -f "$STATE_FILE" ]; then
      # Restore: move windows back from special workspace
      while hyprctl clients -j | ${pkgs.jq}/bin/jq -e '.[] | select(.workspace.name == "special:desktop_stash")' > /dev/null 2>&1; do
        hyprctl dispatch togglespecialworkspace desktop_stash
        hyprctl dispatch movetoworkspacesilent "$(cat "$STATE_FILE")"
        hyprctl dispatch togglespecialworkspace desktop_stash
      done
      rm "$STATE_FILE"
    else
      # Stash: move all windows to special workspace
      WS_ID=$(hyprctl activeworkspace -j | ${pkgs.jq}/bin/jq -r '.id')
      echo "$WS_ID" > "$STATE_FILE"
      WIN_COUNT=$(hyprctl clients -j | ${pkgs.jq}/bin/jq "[.[] | select(.workspace.id == $WS_ID and .class != \"kitty-bg\")] | length")
      for i in $(seq 1 "$WIN_COUNT"); do
        hyprctl dispatch movetoworkspacesilent special:desktop_stash
      done
    fi
  '';
  cava_start = pkgs.writeShellScriptBin "cava_start" ''
    sleep 1 && cava
  '';
  cava_toggle = pkgs.writeShellScriptBin "cava_toggle" ''
    if pkill -f "kitty.*kitty-bg"; then
      exit 0
    else
      kitty --class="kitty-bg" --override background_opacity=0.0 cava_start
    fi
  '';
  bluetooth_toggle = pkgs.writeShellScriptBin "bluetooth_toggle" ''
    #!/usr/bin/env bash
    if bluetoothctl show | grep -q "Powered: yes"; then
      bluetoothctl power off
    else
      bluetoothctl power on
    fi
  '';
  gamepad_idle_inhibit = pkgs.writeShellScriptBin "gamepad_idle_inhibit" ''
    # Holds a systemd idle inhibitor while any gamepad/controller is connected.
    # hypridle respects systemd --what=idle inhibitors, preventing lock + sleep.
    INHIBIT_PID=""

    acquire() {
      [ -n "$INHIBIT_PID" ] && return
      systemd-inhibit --what=idle --who="gamepad-idle-inhibit" \
        --why="Controller connected" --mode=block sleep infinity &
      INHIBIT_PID=$!
    }

    release() {
      [ -z "$INHIBIT_PID" ] && return
      kill "$INHIBIT_PID" 2>/dev/null
      INHIBIT_PID=""
    }

    trap release EXIT INT TERM

    while true; do
      if compgen -G "/dev/input/js*" > /dev/null 2>&1; then
        acquire
      else
        release
      fi
      sleep 5
    done
  '';
  qs_restart = pkgs.writeShellScriptBin "qs_restart" ''
    killall -q quickshell
    sleep 0.2
    ambxst &
  '';

  # Ambxst wrapper: the upstream install.sh now ships a compiled Go binary at
  # ~/.local/src/ambxst/backend/ambxst instead of the old cli.sh. This wrapper
  # replaces the stale /usr/local/bin/ambxst that still points at cli.sh, and
  # sets the QML import paths quickshell needs.
  #
  # The committed backend/ambxst binary lags the Go source upstream (e.g. it
  # still looks for the axctl socket in /tmp while current axctl binds it in
  # $XDG_RUNTIME_DIR, leaving the shell with no focused monitor). Prefer the
  # binary built from source by home.activation.buildAmbxstBackend.
  # Supervises the ambxst shell for the Hyprland session (started from
  # hypr/startup.lua instead of bare `ambxst`).
  #
  # Quickshell owns both the idle listeners and the lockscreen, and the ambxst
  # daemon exits instead of respawning it when qs dies. A crash while locked
  # (e.g. monitors re-plugging on wake) leaves Hyprland's "lockscreen app died"
  # screen with nothing left to recover it. On a crash this restarts ambxst and
  # re-locks; misc.allow_session_lock_restore (options.lua) lets the new lock
  # client take over the dead one. It always re-locks after a crash because the
  # session's lock state isn't queryable — failing closed is the safe default.
  #
  # Clean exits (`ambxst quit` / `reload` go through IPC and log no
  # "qs exited:" line; qs_restart SIGTERMs qs) are left alone. Output is kept in
  # ~/.local/state/ambxst/ since Hyprland's own logs vanish with XDG_RUNTIME_DIR.
  ambxst_supervise = pkgs.writeShellScriptBin "ambxst-supervise" ''
    log_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/ambxst"
    mkdir -p "$log_dir"
    log="$log_dir/ambxst.log"
    [ -f "$log" ] && mv -f "$log" "$log.1"
    : > "$log"
    note() { echo "[ambxst-supervise] $(date '+%F %T') $*" >> "$log"; }

    relock=0
    fast_crashes=0
    while :; do
      start=$(date +%s)
      from=$(( $(wc -l < "$log" 2>/dev/null || echo 0) + 1 ))
      ambxst >> "$log" 2>&1 &
      pid=$!

      if [ "$relock" = 1 ]; then
        # The daemon answers IPC slightly before the QML shell is up.
        for _ in $(seq 1 60); do
          if ambxst lock >/dev/null 2>&1; then
            sleep 2
            ambxst lock >/dev/null 2>&1 || true
            note "re-locked session after crash"
            break
          fi
          sleep 0.5
        done
        relock=0
      fi

      wait "$pid"
      reason=$(tail -n "+$from" "$log" | grep -a "qs exited:" | tail -1 | sed 's/.*qs exited: //')
      case "$reason" in
        ""|"<nil>"|"signal: terminated")
          note "ambxst exited cleanly (''${reason:-ipc shutdown}); not restarting"
          exit 0 ;;
      esac

      if [ $(( $(date +%s) - start )) -lt 30 ]; then
        fast_crashes=$((fast_crashes + 1))
      else
        fast_crashes=0
      fi
      if [ "$fast_crashes" -ge 5 ]; then
        note "quickshell crashed 5 times within 30s each; giving up"
        hyprctl notify 3 15000 0 "ambxst keeps crashing — see $log" >/dev/null 2>&1
        exit 1
      fi
      note "quickshell crashed ($reason); restarting ambxst and re-locking"
      relock=1
      sleep 1
    done
  '';

  ambxst_wrapper = pkgs.writeShellScriptBin "ambxst" ''
    export PATH="$HOME/.local/bin:$PATH"
    export QML2_IMPORT_PATH="$HOME/.local/lib/qml:$QML2_IMPORT_PATH"
    export QML_IMPORT_PATH="$QML2_IMPORT_PATH"
    # Search order: the per-user build from buildAmbxstBackend, then the
    # upstream checkout, then the read-only system copy published by
    # setup/arch/02-install-packages.sh (used by accounts with no checkout of
    # their own — /opt/ambxst is readable by everyone).
    for bin in \
      "$HOME/.local/libexec/ambxst/ambxst" \
      "$HOME/.local/src/ambxst/backend/ambxst" \
      "/opt/ambxst/backend/ambxst" \
      "/opt/ambxst/libexec/ambxst/ambxst"
    do
      if [ -x "$bin" ]; then
        exec "$bin" "$@"
      fi
    done
    echo "ambxst: no ambxst binary found (checked ~/.local/libexec, ~/.local/src and /opt/ambxst)" >&2
    echo "ambxst: run setup/arch/02-install-packages.sh as the admin account to publish /opt/ambxst" >&2
    exit 127
  '';
  wallpaper_random = pkgs.writeShellScriptBin "wallpaper_random" ''
    #!/usr/bin/env bash
    paper=$(find ~/.config/wallpapers/ -name "*" -type f | shuf -n1)
    if [ -n "$paper" ]; then
      if command -v swww >/dev/null 2>&1; then
        if ! swww query >/dev/null 2>&1; then
          swww-daemon > /dev/null 2>&1 &
          sleep 1
        fi
        swww img "$paper" --transition-type simple
      fi
      rm -f ~/active_paper
      cp "$paper" ~/active_paper
      wal -i "$paper" -q -n
      touch ~/.config/wezterm/wezterm.lua
    fi
  '';
  wallpaper_default = pkgs.writeShellScriptBin "wallpaper_default" ''
    #!/usr/bin/env bash
    paper=~/.config/wallpapers/liquid1.jpg
    if command -v swww >/dev/null 2>&1; then
      if ! swww query >/dev/null 2>&1; then
        swww-daemon > /dev/null 2>&1 &
        sleep 1
      fi
      swww img "$paper" --transition-type simple
      rm -f ~/active_paper
      cp "$paper" ~/active_paper
      wal -i "$paper" -q -n
      touch ~/.config/wezterm/wezterm.lua
    fi
  '';
  es_de_here = pkgs.writeShellScriptBin "es-de-here" ''
    # Launch ES-DE filling one monitor at that monitor's native resolution.
    #
    #   es-de-here              -> the currently focused monitor
    #   es-de-here <OUTPUT>     -> a specific output name, e.g. DP-4
    #
    # Placement is decided by Hyprland focus; render size by --resolution.
    # Do NOT use ES-DE's DisplayIndex: it is an SDL display index whose
    # mapping to Wayland outputs is not stable between launches, so ES-DE
    # would intermittently render at the other monitor's resolution.
    set -euo pipefail
    jq=${pkgs.jq}/bin/jq

    sel="''${1:-focused}"
    mon_info="$(hyprctl monitors -j | $jq -r --arg m "$sel" \
      '.[] | select(if $m == "focused" then .focused else .name == $m end)
           | "\(.name) \(.width) \(.height)"')"
    read -r target_mon W H <<< "$mon_info"
    if [ -z "''${W:-}" ]; then
      echo "es-de-here: monitor '$sel' not found (run: hyprctl monitors -j)" >&2
      exit 1
    fi

    # Map the monitor resolution to the closest supported theme aspect ratio.
    aspect_ratio="$(awk -v w="$W" -v h="$H" 'BEGIN {
      r = w / h
      d["1:1"]    = (r - 1.0) ^ 2
      d["4:3"]    = (r - 1.333333) ^ 2
      d["16:10"]  = (r - 1.6) ^ 2
      d["16:9"]   = (r - 1.777778) ^ 2
      d["21:9"]   = (r - 2.333333) ^ 2
      d["32:9"]   = (r - 3.555556) ^ 2
      best = "16:9"; bestd = d["16:9"]
      for (k in d) if (d[k] < bestd) { best = k; bestd = d[k] }
      print best
    }')"

    es_settings="$HOME/ES-DE/settings/es_settings.xml"
    if [ -f "$es_settings" ]; then
      sed -i "s|name=\"ThemeAspectRatio\" value=\"[^\"]*\"|name=\"ThemeAspectRatio\" value=\"$aspect_ratio\"|" "$es_settings"
    fi

    # Make sure only one instance runs at a time.
    killall -q es-de 2>/dev/null || true
    sleep 0.5

    # Focus the target so the new window opens there, then force its size.
    hyprctl dispatch "hl.dsp.focus({ monitor = \"$target_mon\" })" >/dev/null
    exec es-de --resolution "$W" "$H"
  '';
in
{
  imports = [
  ];

  options.nyx.modules.desktop.hypr = {
    enable = mkEnableOption "hypr configuration";
    gpuPackages = mkOption {
      type = types.bool;
      default = true;
      description = "Install GPU-dependent packages (swww, mesa, xwayland, etc.) via Nix. Set false on non-NixOS where system GPU drivers are used.";
    };
    ttyLaunch = mkOption {
      type = types.bool;
      default = false;
      description = "Auto-launch Hyprland from zsh on TTY1 (for systems without a display manager).";
    };

    monitors = mkOption {
      type = with types; nullOr (either path str);
      default = null;
      description = ''
        Content (string) or path to a monitors.lua file. When null, falls back
        to the shared config/.config/hypr/monitors.lua. Set per-host to
        override monitor definitions and workspace rules.
      '';
    };

    browser = mkOption {
      type = types.str;
      default = "google-chrome-stable";
      description = "Browser launched for web links; exported as $BROWSER.";
    };
  };

  config = mkIf cfg.enable {
    home.sessionVariables = {
      EDITOR = "nvim";
      BROWSER = cfg.browser;
      TERMINAL = "kitty";
      SDL_JOYSTICK_HIDAPI_XBOX_ONE = "0";
      SDL_JOYSTICK_HIDAPI_XBOX = "0";
      SDL_GAMECONTROLLERCONFIG = "050000005e0400008e02000030110000,Xbox Wireless Controller,a:b0,b:b1,x:b2,y:b3,back:b6,guide:b8,start:b7,leftstick:b9,rightstick:b10,leftshoulder:b4,rightshoulder:b5,dpup:h0.1,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,leftx:a0,lefty:a1,rightx:a3,righty:a4,lefttrigger:a2,righttrigger:a5,platform:Linux,";
      CLUTTER_BACKEND = "wayland";
      XDG_CURRENT_DESKTOP = "Hyprland";
      XDG_SESSION_DESKTOP = "Hyprland";
      XDG_SESSION_TYPE = "wayland";
      QT_QPA_PLATFORMTHEME = "qt5ct";
      HYPRCURSOR_THEME = "MyCursor";
      HYPRCURSOR_SIZE = "24";
      XCURSOR_THEME = "MyCursor";
      XCURSOR_SIZE = "24";
    };

    # The ambxst wrapper lives in ~/.local/bin and sets QML import paths that
    # quickshell needs. Ensure it precedes /usr/local/bin and system paths.
    home.sessionPath = [ "$HOME/.local/bin" ];

    home.packages = with pkgs; [
      hypridle

      gnome-keyring
      acpi
      mpd
      killall
      #theming
      kdePackages.qt6ct
      libsForQt5.qt5ct
      libsForQt5.qtstyleplugin-kvantum
      pywal

      # --- Custom Scripts ---
      qs_restart
      ambxst_supervise
      gamepad_idle_inhibit
      bluetooth_toggle
      km_ka_restart
      wallpaper_random
      wallpaper_default
      cava_start
      cava_toggle
      show_desktop
      es_de_here
    ] ++ lib.optionals cfg.gpuPackages [
      nwg-displays
      wayland-protocols
      swww
      mesa
      xwayland
      hyprpicker
    ];

    home.pointerCursor = {
      enable = true;
      gtk.enable = true;
      x11.enable = true;
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Classic";
      size = 24;
    };

    #wal templates (superset — all 5)
    home.file.".config/wal/templates/btop".source = ../../../../config/.config/wal/templates/btop;
    home.file.".config/wal/templates/cava".source = ../../../../config/.config/wal/templates/cava;
    home.file.".config/wal/templates/colors-hyprland".source = ../../../../config/.config/wal/templates/colors-hyprland;
    home.file.".config/wal/templates/colors-kitty".source = ../../../../config/.config/wal/templates/colors-kitty;
    home.file.".config/wal/templates/colors-wezterm.lua".source = ../../../../config/.config/wal/templates/colors-wezterm.lua;
    home.file.".config/wal/templates/dunstrc".source = ../../../../config/.config/wal/templates/dunstrc;
    home.file.".config/wal/templates/swaync".source = ../../../../config/.config/wal/templates/swaync;
    #wallpapers directory
    xdg.configFile = lib.mkMerge [
      {
        "wallpapers".source = ../../../../config/.config/wallpapers;
        # ambxst/config is NOT symlinked here — it must be writable so ambxst
        # can persist preset selections. Seeded via home.activation.seedAmbxstConfig below.
        # The Hyprland Lua modules are declared through
        # wayland.windowManager.hyprland.extraLuaFiles below, which also generates
        # hyprland.lua, so ~/.config/hypr/ stays a real writable directory
        # (Ambxst may write there).
        "hypr/hyprlock.conf".source = ../../../../config/.config/hypr/hyprlock.conf;
      }
      # Ambxst shell config is seeded via home.activation.seedAmbxstConfig (writable copy, not symlink)
    ];

    # Seed wallpapers into ~/Pictures/wallpapers/ as real files so ambxst's
    # `find` scan works (it doesn't follow Nix store directory symlinks).
    # User-added wallpapers are preserved (different basenames are never touched).
    # Files whose basename matches a source wallpaper are replaced when the size
    # differs — this catches the case where a previous activation seeded ~130-byte
    # git-lfs pointer stubs before `git lfs pull` ran, and later runs need to
    # swap them out for the real images. Also busts the ambxst thumbnail cache
    # so previews regenerate.
    home.activation.seedWallpapers = lib.hm.dag.entryAfter ["writeBoundary"] ''
      $DRY_RUN_CMD mkdir -p "$HOME/Pictures/wallpapers"
      _changed=0
      for f in "${../../../../config/.config/wallpapers}"/*; do
        [ -f "$f" ] || continue
        dst="$HOME/Pictures/wallpapers/$(basename "$f")"
        if [ ! -e "$dst" ] || [ "$(stat -c%s "$f")" != "$(stat -c%s "$dst")" ]; then
          $DRY_RUN_CMD cp --remove-destination "$f" "$dst"
          $DRY_RUN_CMD chmod 644 "$dst"
          _changed=1
        fi
      done
      if [ "$_changed" = 1 ] && [ -d "$HOME/.cache/ambxst/thumbnails" ]; then
        $DRY_RUN_CMD rm -rf "$HOME/.cache/ambxst/thumbnails"
      fi
    '';

    # Seed ambxst config files as real writable copies (not symlinks) so ambxst
    # can write preset changes. Uses --no-clobber so rebuilds don't overwrite
    # whatever the user last selected.
    home.activation.seedAmbxstConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
      $DRY_RUN_CMD mkdir -p "$HOME/.config/ambxst/config"
      for f in ai.json bar.json compositor.json dock.json system.json theme.json workspaces.json; do
        src="${../../../../config/.config/ambxst/config}/$f"
        dst="$HOME/.config/ambxst/config/$f"
        if [ ! -f "$dst" ] || [ ! -w "$dst" ]; then
          $DRY_RUN_CMD cp --remove-destination "$src" "$dst"
          $DRY_RUN_CMD chmod 644 "$dst"
        fi
      done
    '';

    # Seed ~/.cache/ambxst/wallpapers.json with the correct wallPath on first run.
    # Only creates the file if it doesn't exist, so user changes are preserved.
    # The path must be absolute (QML doesn't expand ~ or $HOME when passed to find).
    home.activation.seedAmbxstWallpapersJson = lib.hm.dag.entryAfter ["writeBoundary"] ''
      _ambxstCache="$HOME/.cache/ambxst"
      _wallpapersJson="$_ambxstCache/wallpapers.json"
      if [ ! -f "$_wallpapersJson" ]; then
        $DRY_RUN_CMD mkdir -p "$_ambxstCache"
        if [ -z "$DRY_RUN_CMD" ]; then
          printf '{\n    "activeColorPreset": "",\n    "currentWall": "",\n    "matugenScheme": "scheme-tonal-spot",\n    "perScreenWallpapers": {},\n    "tintEnabled": false,\n    "wallPath": "%s/Pictures/wallpapers"\n}\n' "$HOME" > "$_wallpapersJson"
        fi
      fi
    '';

    # Seed the wal color cache from the template so Hyprland's
    # `source=~/.cache/wal/colors-hyprland` doesn't fail on first boot
    # (init_colors runs exec-once which is too late — source= is parsed at startup).
    home.activation.seedWalColors = lib.hm.dag.entryAfter ["writeBoundary"] ''
      if [ ! -f "$HOME/.cache/wal/colors-hyprland" ] || [ ! -w "$HOME/.cache/wal/colors-hyprland" ]; then
        $DRY_RUN_CMD mkdir -p "$HOME/.cache/wal"
        $DRY_RUN_CMD cp --remove-destination "$HOME/.config/wal/templates/colors-hyprland" "$HOME/.cache/wal/colors-hyprland"
        $DRY_RUN_CMD chmod 644 "$HOME/.cache/wal/colors-hyprland"
      fi
    '';

    # Ambxst's installed wrapper still points at the old cli.sh; override it in
    # ~/.local/bin (which precedes /usr/local/bin in PATH) so no sudo is needed.
    # Also keep the shell_repo marker current so the binary can locate shell sources.
    home.file."${config.home.homeDirectory}/.local/bin/ambxst".source = "${ambxst_wrapper}/bin/ambxst";

    home.activation.fixAmbxstRepoMarker = lib.hm.dag.entryAfter ["writeBoundary"] ''
      $DRY_RUN_CMD mkdir -p "$HOME/.local/share/ambxst"
      # Prefer the user's own checkout; accounts without one use the read-only
      # system copy so the backend can still find the shell sources.
      repo="$HOME/.local/src/ambxst"
      [ -d "$repo" ] || repo="/opt/ambxst"
      $DRY_RUN_CMD printf '%s\n' "$repo" > "$HOME/.local/share/ambxst/shell_repo"
    '';

    # Build the ambxst backend from source outside the upstream checkout (so
    # `ambxst update` / git pull stay clean). Rebuilds only when HEAD moves.
    home.activation.buildAmbxstBackend = lib.hm.dag.entryAfter ["writeBoundary"] ''
      src="$HOME/.local/src/ambxst"
      out="$HOME/.local/libexec/ambxst"
      # No local checkout (fresh family account): build from the read-only
      # system copy published by setup/arch/02-install-packages.sh instead.
      [ -d "$src/backend" ] || src="/opt/ambxst"
      if [ -d "$src/backend" ]; then
        rev=$(${pkgs.git}/bin/git -C "$src" rev-parse HEAD 2>/dev/null || echo unknown)
        if [ ! -x "$out/ambxst" ] || [ "$(cat "$out/rev" 2>/dev/null)" != "$rev" ]; then
          $DRY_RUN_CMD mkdir -p "$out"
          if $DRY_RUN_CMD env -C "$src/backend" CGO_ENABLED=0 ${pkgs.go}/bin/go build -mod=vendor -o "$out/ambxst.new" ./cmd/ambxst; then
            $DRY_RUN_CMD mv -f "$out/ambxst.new" "$out/ambxst"
            $DRY_RUN_CMD printf '%s\n' "$rev" > "$out/rev"
          else
            echo "warning: ambxst backend build failed; wrapper falls back to the committed binary" >&2
          fi
        fi
      fi
    '';

    xdg.portal = {
      # Forced: the hyprland HM module sets enable = false when portalPackage
      # is null (non-NixOS hosts, see wayland.windowManager.hyprland below).
      enable = mkForce true;
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      config = {
        common = {
          default = [
            "hyprland"
          ];
        };
      };
    };

    # Launch Hyprland automatically after login on tty1 (no display manager)
    nyx.modules.shell.zsh.profileExtra = mkIf cfg.ttyLaunch ''
      if [ -z "$DISPLAY" ] && [ "''${XDG_VTNR}" -eq 1 ]; then
        # Ensure Nix profile is sourced before launching Hyprland
        if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
          . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
        fi
        # Source home-manager session variables so they reach Hyprland and all child processes
        if [ -e "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
          . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
        fi
        exec start-hyprland
      fi
    '';

    wayland.windowManager.hyprland = {
      # The repo config is Lua (home/config/.config/hypr/*.lua). Declaring the
      # modules here lets the Home Manager module generate hyprland.lua itself
      # (package.path + require calls + the systemd activation hook). Installing
      # a hand-written entrypoint behind Home Manager's back made it think no
      # configuration existed and shadowed its generated startup hooks.
      configType = "lua";
      extraLuaFiles = {
        monitors.content =
          if cfg.monitors == null then
            ../../../../config/.config/hypr/monitors.lua
          else
            cfg.monitors;
        startup = ../../../../config/.config/hypr/startup.lua;
        options = ../../../../config/.config/hypr/options.lua;
        binds = ../../../../config/.config/hypr/binds.lua;
        rules = ../../../../config/.config/hypr/rules.lua;
      };
      # hyprexpo and hyprwinwrap were dropped from hyprland-plugins upstream as
      # unmaintained (hyprwm/hyprland-plugins#663). hyprexpo now ships in Hyprland
      # core; hyprwinwrap has no replacement. Nothing else is referenced by name,
      # so no external plugins are installed.
      plugins = [];
      package = null;
      # On non-NixOS hosts the system (pacman) portal is used. The Nix build of
      # hyprland-share-picker looks for /run/opengl-driver, fails GBM init and
      # aborts — and since ~/.nix-profile/bin precedes /usr/bin, the pacman
      # portal would launch the Nix picker, breaking all screen sharing.
      portalPackage = mkIf (!cfg.gpuPackages) null;
      enable = true;
      systemd = {
        enable = true;
        variables = ["--all"];
      };
      xwayland.enable = true;
    };

    services.swaync = {
      enable = true;
      settings = {
        positionX = "right";
        positionY = "top";
        layer = "overlay";
        control-center-margin-top = 10;
        control-center-margin-bottom = 0;
        control-center-margin-right = 10;
        control-center-margin-left = 0;
        notification-icon-size = 64;
        notification-window-width = 500;
        control-center-width = 500;
        timeout = 10;
        timeout-low = 5;
        timeout-critical = 0;
        transition-time = 200;
        hide-on-clear = false;
        hide-on-action = true;
        script-fail-notify = true;
        widgets = [ "inhibitors" "title" "dnd" "notifications" ];
        widget-config = {
          inhibitors = {
            text = "Inhibitors";
            button-text = "Clear All";
            clear-all-button = true;
          };
          title = {
            text = "Notifications";
            clear-all-button = true;
            button-text = "Clear All";
          };
          dnd = {
            text = "Do Not Disturb";
          };
        };
      };
      # Style is generated dynamically by pywal via the swaync wal template.
      # ambxst-color-bridge copies ~/.cache/wal/swaync → ~/.config/swaync/style.css
      # and reloads swaync on each wallpaper change.
    };
  };
}
