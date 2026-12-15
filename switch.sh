osName=$(uname -s)
hostName=$(uname -n)
userName=$(whoami)

# Keep git-lfs objects (wallpapers, etc.) in sync on every rebuild. The
# home-manager git module only configures the lfs filter after a switch has
# run at least once, so freshly cloned repos need this to replace pointer
# stubs with the real files before home-manager symlinks them into $HOME.
if command -v git-lfs &>/dev/null; then
  git lfs install --local &>/dev/null || true
  git lfs pull || true
fi

if [[ $osName == "Darwin" ]]; then
  if [ -f /usr/local/bin/warp-cli ]; then
    # disable because nixos.org certs aren't trusted.
    warp-cli disconnect
  fi
  if [ -e /run/current-system ] || command -v darwin-rebuild &>/dev/null; then
    # nix-darwin host -> flake darwinConfigurations (mwdavis-workm1, L241729, EU-L260076).
    sudo --preserve-env=SSH_AUTH_SOCK darwin-rebuild switch --flake .
    if [ $? -eq 0 ] && command -v sketchybar &>/dev/null; then
      brew services restart sketchybar
    fi
  else
    # Standalone home-manager host without nix-darwin -> flake homeConfigurations
    # (hestia). Requires an explicit .#$hostName; there is no default.
    home-manager switch --show-trace -b backup --flake .#$hostName
  fi
elif [[ $userName == "nix-on-droid" ]]; then
  nix-on-droid switch --show-trace --flake .
elif [ -f /etc/arch-release ]; then
  setup/arch/02-install-packages.sh --sync
  _HM_CMD="home-manager switch --show-trace -b backup --flake .#$hostName"
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    dbus-run-session bash -c "$_HM_CMD"
  else
    eval "$_HM_CMD"
  fi
elif [ -f /etc/dgx-release ] || grep -qi 'dgx' /etc/os-release 2>/dev/null; then
  setup/dgx/01-install-packages.sh --sync
  home-manager switch --show-trace -b backup --flake .#$hostName
elif grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
  # NixOS-WSL: build and set as the boot generation; it activates on the next
  # WSL restart (`wsl --shutdown`) instead of switching the live system.
  sudo nixos-rebuild boot --show-trace --flake .#$hostName
else
  sudo nixos-rebuild switch --show-trace --flake .#$hostName
fi
