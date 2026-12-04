#!/usr/bin/env bash
# Activate the family (kid) home-manager configurations on prometheus.
#
# Kid accounts are plain Arch users: they cannot read this repo (the admin
# home is 0700) and have no `home-manager` on PATH, so the admin account builds
# each `prometheus-*` homeConfiguration and runs its activation package as the
# target user. SDDM's nyx-hyprland-session wrapper then sources that user's
# hm-session-vars.sh at login, so no further setup is needed on their side.
#
# Usage: ./family-switch.sh [attr ...]
#   With no arguments, every homeConfiguration named prometheus-* is rebuilt.
#   Pass one or more flake attrs (e.g. prometheus-henry) to limit the run.
set -euo pipefail

cd "$(dirname "$(readlink -f "$0")")"

if [[ $EUID -eq 0 ]]; then
  echo "family-switch.sh: run as the admin account, not root (it needs your nix profile)" >&2
  exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "family-switch.sh: jq is required" >&2
  exit 1
fi

if [[ $# -gt 0 ]]; then
  attrs=("$@")
else
  # Map each prometheus-* flake attr to the account that owns it.
  mapfile -t attrs < <(
    nix eval --json .#homeConfigurations --apply '
      cs: builtins.attrNames
        (builtins.listToAttrs
          (map (n: { name = n; value = null; })
            (builtins.filter (n: builtins.match "prometheus-.*" n != null)
              (builtins.attrNames cs))))' | jq -r '.[]'
  )
fi

if [[ ${#attrs[@]} -eq 0 ]]; then
  echo "family-switch.sh: no prometheus-* homeConfigurations found" >&2
  exit 1
fi

failed=0
for attr in "${attrs[@]}"; do
  user=$(nix eval --raw ".#homeConfigurations.${attr}.config.home.username")
  echo "==> ${attr} (${user})"

  if ! id "$user" >/dev/null 2>&1; then
    echo "    skipping: no such local account '$user'" >&2
    failed=1
    continue
  fi
  if [[ "$(id -u)" == "$(id -u "$user")" ]]; then
    echo "    skipping: $attr is the current user; use ./switch.sh instead" >&2
    continue
  fi

  out=$(nix build --no-link --print-out-paths ".#homeConfigurations.${attr}.activationPackage")

  uid=$(id -u "$user")
  if [[ -S "/run/user/${uid}/bus" ]]; then
    # The account has a live systemd user manager (logged in at SDDM): give the
    # activation script that bus so user units get reloaded.
    if ! sudo -u "$user" -H env \
      XDG_RUNTIME_DIR="/run/user/${uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" \
      "$out/activate"; then
      echo "    activation failed for $user" >&2
      failed=1
    fi
  else
    # Not logged in: activation still writes all the profile files; the
    # private bus keeps dbus-update-activation-environment from erroring.
    if ! sudo -u "$user" -H dbus-run-session -- "$out/activate"; then
      echo "    activation failed for $user" >&2
      failed=1
    fi
  fi
done

if [[ $failed -ne 0 ]]; then
  echo "family-switch.sh: one or more activations failed" >&2
  exit 1
fi
echo "Family configurations activated."
