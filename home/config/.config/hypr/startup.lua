-- One chained command: as separate exec_cmds these race, and kanshi can restart before
-- WAYLAND_DISPLAY lands in the systemd env ("failed to connect to display" -> start-limit-hit).
hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP; dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP; systemctl --user reset-failed kanshi; systemctl --user restart kanshi")
hl.exec_cmd("hyprctl keyword source ~/.cache/wal/colors-hyprland")

hl.on("hyprland.start", function()
  hl.exec_cmd("dbus-update-activation-environment --all")
  hl.exec_cmd([[gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark']])
  hl.exec_cmd("wl-clip-persist --clipboard regular")
  -- hyprpm state is per-user (/var/cache/hyprpm/$USER) and creating it needs sudo; family
  -- accounts have none, so an unguarded reload spams "Failed to run a superuser cmd" notifications.
  hl.exec_cmd([[[ -d "/var/cache/hyprpm/$USER" ] && hyprpm reload -n]])
  hl.exec_cmd("gamepad_idle_inhibit >/dev/null 2>&1")
  -- Supervised: restarts ambxst and re-locks if quickshell crashes (see hypr/default.nix).
  hl.exec_cmd("ambxst-supervise")
  hl.exec_cmd("~/.config/kmonad/selectKBD.sh")
end)
