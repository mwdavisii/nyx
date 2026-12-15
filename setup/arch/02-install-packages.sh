#!/usr/bin/env bash
# =============================================================================
# Nyx Arch Linux package manager — idempotent, re-runnable
# =============================================================================
# Installs all system-level packages (pacman + AUR) for the Nyx desktop.
#
# Usage:
#   ./02-install-packages.sh          # Interactive — prompts for optional packages
#   ./02-install-packages.sh --sync   # Non-interactive — core + AUR only, no prompts
#
# Safe to re-run at any time. Uses --needed to skip already-installed packages.
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()  { echo "==> $*"; }
warn()  { echo "WARNING: $*" >&2; }
die()   { echo "FATAL: $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
[[ "$(id -u)" -ne 0 ]] || die "Do not run as root. This script uses sudo where needed."
ping -c 1 -W 3 archlinux.org &>/dev/null || die "No network connectivity. Connect first (nmtui)."

# ---------------------------------------------------------------------------
# Sudo — prompt once, grant NOPASSWD for the duration of the script
# ---------------------------------------------------------------------------
# sudo's credential cache doesn't survive long AUR builds or polkit calls,
# so we create a temporary NOPASSWD sudoers rule immediately after the single
# password prompt and remove it on exit.
_NYX_SUDOERS="/etc/sudoers.d/nyx-install-tmp"
sudo -v
sudo sh -c "echo '${USER} ALL=(ALL) NOPASSWD: ALL' > '${_NYX_SUDOERS}' && chmod 440 '${_NYX_SUDOERS}'"
trap 'sudo rm -f "${_NYX_SUDOERS}"' EXIT

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------
SYNC_MODE=false
if [[ "${1:-}" == "--sync" ]]; then
  SYNC_MODE=true
fi

# ---------------------------------------------------------------------------
# Interactive prompts (collected upfront, skipped in --sync mode)
# ---------------------------------------------------------------------------
INSTALL_AMD_GAMING="n"
INSTALL_GAMES="n"
INSTALL_OLLAMA="n"
INSTALL_NORDVPN="n"
INSTALL_PROTONVPN="n"
INSTALL_TAILSCALE="n"
INSTALL_WORK_AGENTS="n"
INSTALL_SDR="n"
INSTALL_DOCKER="n"
INSTALL_3DPRINTING="n"

if [[ "$SYNC_MODE" == false ]]; then
  echo ""
  echo "============================================================"
  echo "  Nyx Arch Linux Package Installer"
  echo "============================================================"
  echo ""

  if [[ "$(hostname)" != "prometheus" ]]; then
    read -rp "Install gaming packages (Steam, Lutris, etc.)? [y/N] " games_input
    INSTALL_GAMES="${games_input,,}"

    read -rp "Install AMD graphics driverspackages (Vulkan, etc.)? [y/N] " amd_input
    INSTALL_AMD_GAMING="${amd_input,,}"
  else
    info "prometheus: gaming is always installed (family gaming PC) — skipping prompts."
  fi

  read -rp "Install Ollama with ROCm (local LLM inference on AMD GPU)? [y/N] " ollama_input
  INSTALL_OLLAMA="${ollama_input,,}"

  read -rp "Install NordVPN? [y/N] " nordvpn_input
  INSTALL_NORDVPN="${nordvpn_input,,}"

  read -rp "Install ProtonVPN? [y/N] " protonvpn_input
  INSTALL_PROTONVPN="${protonvpn_input,,}"

  read -rp "Install Tailscale? [y/N] " tailscale_input
  INSTALL_TAILSCALE="${tailscale_input,,}"

  read -rp "Install work security tools (CrowdStrike, Cisco VPN)? [y/N] " work_input
  INSTALL_WORK_AGENTS="${work_input,,}"

  read -rp "Install SDR packages (SDR++, GQRX, rtl-sdr driver)? [y/N] " sdr_input
  INSTALL_SDR="${sdr_input,,}"

  read -rp "Install Docker & Docker Compose? [y/N] " docker_input
  INSTALL_DOCKER="${docker_input,,}"

  read -rp "Install 3D printing tools (Bambu Studio + OpenSCAD)? [y/N] " printing_input
  INSTALL_3DPRINTING="${printing_input,,}"

  echo ""
fi

# ---------------------------------------------------------------------------
# Host defaults — prometheus is the family gaming PC
# ---------------------------------------------------------------------------
# Gaming is not optional there: force the AMD driver and Steam/Lutris/gamemode/
# ES-DE blocks on for every run, including --sync, so re-running this script
# keeps the machine provisioned without prompts. Other hosts keep the
# interactive opt-in above.
if [[ "$(hostname)" == "prometheus" ]]; then
  INSTALL_GAMES="y"
  INSTALL_AMD_GAMING="y"
  info "prometheus: forcing gaming + AMD driver packages (family gaming PC)."
fi

# ---------------------------------------------------------------------------
# Step 1 — AUR helper (yay)
# ---------------------------------------------------------------------------

if ! command -v yay &>/dev/null; then
  info "Installing yay (AUR helper)..."
  sudo pacman -S --needed --noconfirm base-devel git
  tmp_dir=$(mktemp -d)
  git clone https://aur.archlinux.org/yay-bin.git "$tmp_dir/yay-bin"
  (cd "$tmp_dir/yay-bin" && makepkg -si --noconfirm)
  rm -rf "$tmp_dir"
else
  info "yay already installed: $(yay --version | head -1)"
fi

# ---------------------------------------------------------------------------
# Step 2 — Core desktop packages (pacman)
# ---------------------------------------------------------------------------

info "Installing core desktop packages..."

# Migrate opencode from the AUR package (opencode-bin) to the official repo
# package (opencode). The two packages conflict, so the AUR build must be
# removed before the pacman install below can add the official package.
if pacman -Q opencode-bin &>/dev/null && ! pacman -Q opencode &>/dev/null; then
  info "Migrating opencode from AUR (opencode-bin) to official repo (opencode)..."
  sudo pacman -R --noconfirm opencode-bin
fi

# sddm and the qt6-* greeter modules double as the family display manager
# stack; only prometheus enables the service (see Step 12b). Installing them
# here keeps the package set in one place so a re-run always converges.
sudo pacman -S --needed --noconfirm \
  \
  foot kitty alacritty \
  chromium \
  linux-headers \
  dkms \
  v4l2loopback-dkms \
  \
  hyprland \
  hyprpm \
  hyprlock \
  \
  sddm \
  qt6-svg \
  qt6-virtualkeyboard \
  qt6-wayland \
  \
  xdg-desktop-portal-hyprland \
  xdg-desktop-portal-gtk \
  xorg-xwayland \
  wayland-utils \
  gnome-keyring \
  libsecret \
  polkit \
  rtkit \
  ntfs-3g \
  ghostscript \
  system-config-printer \
  cups \
  bc \
  foomatic-db-engine \
  foomatic-db-engine \
  obs-studio \
  easyeffects \
  calf \
  lsp-plugins \
  mda.lv2 \
  zam-plugins \
  rnnoise \
  rubberband \
  pipewire \
  wireplumber \
  pipewire-alsa \
  pipewire-pulse \
  pipewire-jack \
  helvum \
  pavucontrol \
  pamixer \
  playerctl \
  base-devel \
  git-lfs \
  cmake \
  cpio \
  meson \
  \
  networkmanager \
  wpa_supplicant \
  iw \
  wireless_tools \
  network-manager-applet \
  nm-connection-editor \
  \
  bluez \
  bluez-utils \
  blueman \
  \
  wlr-randr \
  grim \
  slurp \
  wl-clipboard \
  kanshi \
  scrcpy \
  hyprpicker \
  \
  thunar \
  gvfs \
  tumbler \
  gnome-calculator \
  gtksourceview4 \
  pychess \
  \
  libinput \
  \
  acpi \
  cava \
  kmonad \
  \
  fish \
  pybind11 \
  aubio \
  ddcutil \
  lm_sensors \
  brightnessctl \
  swappy \
  libqalculate \
  power-profiles-daemon \
  mpdecimal \
  glib2 \
  ttf-cascadia-code-nerd \
  ttf-jetbrains-mono-nerd \
  \
  noto-fonts \
  noto-fonts-cjk \
  noto-fonts-emoji \
  ttf-firacode-nerd \
  \
  asciinema \
  zip \
  unzip \
  flatpak \
  \
  blender \
  calibre \
  telegram-desktop \
  python-msgpack \
  openai-codex \
  opencode

# ---------------------------------------------------------------------------
# Step 3 — AMD gaming (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_AMD_GAMING" == "y" ]]; then
  info "Enabling multilib repository..."
  # Uncomment [multilib] and its Include line
  sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' /etc/pacman.conf
  sudo pacman -Sy --noconfirm

  info "Installing AMD graphics drivers and gaming packages..."
  sudo pacman -S --needed --noconfirm \
    mesa \
    vulkan-radeon \
    libva-mesa-driver \
    xf86-video-amdgpu \
    vulkan-tools \
    lib32-mesa \
    lib32-vulkan-radeon
fi

if [[ "$INSTALL_GAMES" == "y" ]]; then
  info "Enabling multilib repository..."
  # Uncomment [multilib] and its Include line
  sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' /etc/pacman.conf
  sudo pacman -Sy --noconfirm

  info "Installing gaming packages..."
  sudo pacman -S --needed --noconfirm \
    steam \
    lutris \
    gamemode \
    lib32-gamemode

  info "Installing AUR gaming packages..."
  yay -S --needed --noconfirm \
    xpadneo-dkms \
    heroic-games-launcher-bin

  # ES-DE (EmulationStation Desktop Edition) — launched by `es-de-here` from
  # the hypr module. Builds from source and pulls AUR-only `freeimage`, so use
  # the system PATH (Nix cmake/pkg-config breaks these builds) and keep it in
  # its own call so a failed build is reported loudly without aborting the run.
  info "Installing ES-DE (emulationstation-de) from AUR..."
  if ! PKG_CONFIG_PATH=/usr/lib/pkgconfig:/usr/share/pkgconfig \
       PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin \
       yay -S --needed --noconfirm emulationstation-de; then
    warn "emulationstation-de build FAILED — es-de-here (Super+E) will do nothing until it is installed"
  fi
fi

# ---------------------------------------------------------------------------
# Step 4 — Ollama + ROCm (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_OLLAMA" == "y" ]]; then
  info "Installing ROCm runtime and Ollama with AMD GPU support..."
  sudo pacman -S --needed --noconfirm \
    rocm-hip-runtime \
    rocm-smi-lib

  info "Installing Ollama (ROCm) from AUR..."
  yay -S --needed --noconfirm \
    ollama-rocm
fi

# ---------------------------------------------------------------------------
# Step 5 — NordVPN (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_NORDVPN" == "y" ]]; then
  if ! command -v nordvpn &>/dev/null; then
    info "Installing NordVPN..."
    yay -S --needed --noconfirm nordvpn-bin
    sudo systemctl enable --now nordvpnd
    echo ""
    echo "  NordVPN installed. Log in after this script finishes:"
    echo "    nordvpn login"
    echo "    nordvpn connect"
  else
    info "NordVPN already installed."
  fi
fi

# ---------------------------------------------------------------------------
# Step 6 — ProtonVPN (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_PROTONVPN" == "y" ]]; then
  if ! command -v protonvpn &>/dev/null; then
    info "Installing ProtonVPN..."
    sudo pacman -S --needed --noconfirm proton-vpn-gtk-app
    echo ""
    echo "  ProtonVPN installed. Launch and log in after this script finishes."
  else
    info "ProtonVPN already installed."
  fi
fi

# ---------------------------------------------------------------------------
# Step 7 — Tailscale (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_TAILSCALE" == "y" ]]; then
  info "Installing Tailscale..."
  sudo pacman -S --needed --noconfirm tailscale
  sudo systemctl enable --now tailscaled
  echo ""
  echo "  Tailscale installed. Authenticate after this script finishes:"
  echo "    sudo tailscale up"
fi

# ---------------------------------------------------------------------------
# Step 8 — AUR packages (always)
# ---------------------------------------------------------------------------

info "Installing AUR packages..."

# Use system PATH to prevent Nix toolchain from contaminating AUR builds
_SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
_PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig
PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --needed --noconfirm \
  quickshell-git \
  app2unit \
  google-chrome \
  claude-code \
  claude-desktop-bin \
  ttf-material-symbols-variable \
  ttf-rubik-vf \
  swww \
  nwg-displays \
  obsidian \
  sublime-text-4 \
  discord_arch_electron \
  signal-desktop \
  nextcloud-client \
  slack-desktop \
  stockfish \
  lc0 \
  wezterm-git \
  ytm-player \
  python-dbus-fast \
  asciinema-agg-bin \
  obs-source-clone \

# Rebuild quickshell-git if the system Qt was updated since the last build.
# --needed skips reinstall even when Qt changes, causing ABI crashes at runtime.
# Track success — ambxst depends on a working quickshell.
_QS_OK=true
_SYS_QT=$(pacman -Q qt6-base 2>/dev/null | awk '{print $2}' | cut -d- -f1)
_QS_BUILT_QT=$(strings /usr/bin/qs 2>/dev/null | grep -oP 'qt6/\w+/\K\d+\.\d+\.\d+' | sort -u | head -1)
if [[ -n "$_QS_BUILT_QT" && -n "$_SYS_QT" && "$_QS_BUILT_QT" != "$_SYS_QT" ]]; then
  warn "quickshell built against Qt $_QS_BUILT_QT but system is Qt $_SYS_QT — rebuilding..."
  # cpptrace must be rebuilt first: its installed cmake config bakes in C++20
  # module sources and build-tree paths from the previous Qt version. Without a
  # clean rebuild, quickshell's cmake configure fails on the stale cpptrace
  # module targets.
  info "Rebuilding cpptrace against Qt $_SYS_QT first..."
  if ! PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --rebuild --noconfirm cpptrace; then
    warn "cpptrace rebuild FAILED — quickshell rebuild will likely fail too"
  fi
  # Remove stale cpptrace cmake target configs left over from previous builds.
  # The AUR cpptrace package ships both static (.a) and shared (.so) libraries.
  # A previous RelWithDebInfo build leaves a cpptrace-targets-relwithdebinfo.cmake
  # that points at the static archive; when quickshell (also RelWithDebInfo) picks
  # it up, linking fails because the .a's transitive deps (libunwind, libdwarf)
  # aren't declared. Keeping only the noconfig target ensures the shared .so is used.
  if ls /usr/lib/cmake/cpptrace/cpptrace-targets-relwithdebinfo.cmake &>/dev/null; then
    info "Removing stale cpptrace static-library cmake config..."
    sudo rm -f /usr/lib/cmake/cpptrace/cpptrace-targets-relwithdebinfo.cmake
  fi
  if PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --rebuild --noconfirm quickshell-git; then
    info "quickshell rebuilt successfully against Qt $_SYS_QT"
  else
    warn "quickshell rebuild FAILED — Qt-dependent packages (ambxst) will be skipped"
    _QS_OK=false
  fi
else
  info "quickshell Qt version OK (${_QS_BUILT_QT:-unknown})"
fi

# obs-backgroundremoval: AUR build that breaks in two ways --
#   1. opencv/onnxruntime soname bumps (e.g. opencv 5.0 -> 5.1 renamed
#      libopencv_*.so.500 -> .so.501) leave it linked against missing libs, and
#      --needed won't rebuild it.
#   2. makepkg's default LTO drops fetchStringFromUrl() from the static
#      CurlClient archive, so the rebuilt .so has an undefined symbol and OBS
#      refuses to load it ("not able to load all third-party plugins").
# Build it with a makepkg.conf that disables LTO, and rebuild whenever the
# installed plugin has unresolved libraries or the missing symbol.
_OBR_SO=/usr/lib/obs-plugins/obs-backgroundremoval.so
_obr_broken() {
  [[ ! -f "$_OBR_SO" ]] && return 0
  ldd "$_OBR_SO" 2>/dev/null | grep -q "not found" && return 0
  nm -D --undefined-only "$_OBR_SO" 2>/dev/null | grep -q fetchStringFromUrl && return 0
  return 1
}
if _obr_broken; then
  info "Building obs-backgroundremoval (LTO disabled)..."
  _OBR_CONF=$(mktemp --suffix=.makepkg.conf)
  cat > "$_OBR_CONF" <<'CONF'
source /etc/makepkg.conf
for _c in /etc/makepkg.conf.d/*.conf; do [[ -r "$_c" ]] && source "$_c"; done
OPTIONS=("${OPTIONS[@]/#lto/!lto}")
CONF
  if PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --rebuild --noconfirm \
       --makepkgconf "$_OBR_CONF" obs-backgroundremoval && ! _obr_broken; then
    info "obs-backgroundremoval built and links cleanly"
  else
    warn "obs-backgroundremoval build FAILED or still broken — OBS background removal will be unavailable"
  fi
  rm -f "$_OBR_CONF"
else
  info "obs-backgroundremoval OK"
fi

info "Installing bun (JavaScript runtime)..."
if ! command -v bun &>/dev/null; then
  curl -fsSL https://bun.sh/install | bash
else
  info "bun already installed: $(bun --version)"
fi

info "Updating Hyprland plugin manager (hyprpm)..."
# Use system cmake/pkg-config, not Nix's, which can't find system packages
_SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
_PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig
PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" hyprpm update || warn "hyprpm update failed, skipping plugins"
# hyprwinwrap (and hyprexpo) were dropped from hyprland-plugins upstream as
# unmaintained (hyprwm/hyprland-plugins#663). Remaining plugins are
# borders-plus-plus, csgo-vulkan-fix, hyprbars, and hyprfocus. Nothing in the
# Hyprland config references a plugin by name, so nothing is enabled here.
# ---------------------------------------------------------------------------
# Step 8b — Ambxst shell
# ---------------------------------------------------------------------------

if [[ "$_QS_OK" == false ]]; then
  warn "Skipping ambxst — quickshell Qt rebuild failed (Qt $_QS_BUILT_QT != $_SYS_QT)"
else
  info "Installing Ambxst shell..."
  # Use system PATH so Ambxst's internal yay/makepkg builds don't pick up
  # Nix's pkg-config/cmake (which can't find system libs like glib-2.0, mpdecimal)
  _SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
  _PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig
  if [ ! -d "$HOME/.local/src/ambxst" ]; then
    PATH="$_SYSPATH" PKG_CONFIG_PATH="$_PKGCFG" bash <(curl -sL get.axeni.de/ambxst) || warn "Ambxst install failed — continuing"
  else
    info "Ambxst already installed. Updating source..."
    # Stash local shell edits (e.g. Brightness.qml) so upstream updates can land.
    git -C "$HOME/.local/src/ambxst" pull --autostash || warn "Ambxst git pull failed — continuing"
    # axctl is a separate binary that must stay in sync with ambxst.
    # ambxst >= v1.1.3 requires axctl to support the -c <config> flag (added in
    # axctl v0.0.9+). Without it the axctl daemon never starts, AxctlService
    # has no focusedMonitor, and all bar button clicks silently do nothing.
    info "Updating axctl (required for bar button IPC)..."
    PATH="$_SYSPATH" bash <(curl -sL get.axeni.de/axctl) || warn "axctl update failed — continuing"
  fi
fi

# Publish a read-only snapshot of the shell to /opt/ambxst so every account on
# the machine can run it. Family/kid accounts cannot read the admin's 0700
# home, so $HOME/.local/src/ambxst is invisible to them, and each of them
# re-downloading ambxst would be wasteful. The Hyprland module's wrapper and
# activations fall back to /opt/ambxst when a user has no checkout of their own.
# This is a snapshot: it is only refreshed when this script runs as the admin.
if [ -d "$HOME/.local/src/ambxst" ]; then
  info "Publishing read-only Ambxst copy to /opt/ambxst..."
  sudo mkdir -p /opt/ambxst
  if command -v rsync &>/dev/null; then
    sudo rsync -a --delete --exclude=.git "$HOME/.local/src/ambxst/" /opt/ambxst/ \
      || warn "rsync to /opt/ambxst failed — other accounts keep the previous copy"
  else
    # No rsync on this box: stream a tar of the tree instead, still skipping .git.
    if ! tar -C "$HOME/.local/src/ambxst" -cf - --exclude=.git . | sudo tar -C /opt/ambxst -xf -; then
      warn "tar copy to /opt/ambxst failed — other accounts keep the previous copy"
    fi
  fi
  sudo chmod -R a+rX /opt/ambxst \
    || warn "chmod on /opt/ambxst failed — other accounts may not be able to read it"
fi



# ---------------------------------------------------------------------------
# Step 8c — Flatpak apps
# ---------------------------------------------------------------------------

info "Configuring Flatpak and installing apps..."
# --if-not-exists still fetches the .flatpakrepo first, so skip the network
# call entirely when the remote is already configured.
if ! flatpak remotes --user --columns=name | grep -qx flathub; then
  flatpak remote-add --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo \
    || warn "Failed to add Flathub remote — skipping"
fi
flatpak install --user -y flathub com.github.iwalton3.jellyfin-media-player || warn "jellyfin-media-player Flatpak install failed — skipping"

# ---------------------------------------------------------------------------
# Step 8d — Discord forced-upgrade bypass (pacman hook)
# ---------------------------------------------------------------------------
# discord_arch_electron lags upstream Discord by hours-to-days. When the
# Discord server requires a newer client than the AUR package, the app
# shows a forced "Update Required" screen and refuses to load. Setting
# SKIP_HOST_UPDATE in each user's settings.json bypasses the host-update
# gate. The pacman hook re-applies the setting after every install/upgrade
# so the fix survives package updates.

info "Installing Discord version-bump pacman hook..."

_HOOK_SRC="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/hooks"
sudo install -Dm755 "${_HOOK_SRC}/nyx-discord-bump-version" /usr/local/bin/nyx-discord-bump-version
sudo install -Dm644 "${_HOOK_SRC}/discord-version-bump.hook" /etc/pacman.d/hooks/discord-version-bump.hook

# Apply once now — the hook only fires on future install/upgrade transactions.
sudo /usr/local/bin/nyx-discord-bump-version || warn "Discord version bump failed — discord_arch_electron may not be installed yet"

# ---------------------------------------------------------------------------
# Step 9 — Work security tools (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_WORK_AGENTS" == "y" ]]; then
  info "Installing work security tools..."

  # CrowdStrike Falcon (EDR agent)
  if ! systemctl list-unit-files falcon-sensor.service &>/dev/null; then
    info "Installing CrowdStrike Falcon..."
    yay -S --noconfirm falcon-sensor
  else
    info "falcon-sensor already installed."
  fi

  # Cisco Secure Client (VPN)
  if ! command -v csc-vpn &>/dev/null; then
    info "Installing Cisco Secure Client..."
    yay -S --noconfirm cisco-secure-client
    sudo systemctl enable --now vpnagentd
  else
    info "Cisco Secure Client already installed."
  fi

  #CLoudflare Warp
  if ! command -v warp-cli &>/dev/null; then
    info "Installing Cloudflare WARP..."
    yay -S --noconfirm cloudflare-warp-bin
    echo ""
    echo "  WARP installed. After this script finishes, register and connect:"
    echo "    sudo systemctl enable --now warp-svc"
    echo "    warp-cli registration new"
    echo "    warp-cli connect"
  else
    info "WARP already installed: $(warp-cli --version 2>/dev/null || echo 'version unknown')"
  fi
fi

# ---------------------------------------------------------------------------
# Step 11 — Disable ethernet autoconnect (shared dock, WiFi-only machine)
# ---------------------------------------------------------------------------

if [[ "$(hostname)" == "L242731" ]]; then
  info "Disabling autoconnect on all ethernet connections (work dock machine)..."
  while IFS= read -r conn; do
    sudo nmcli connection modify "$conn" connection.autoconnect no
    info "  autoconnect disabled: $conn"
  done < <(nmcli -t -f NAME,TYPE connection show | awk -F: '$2 ~ /ethernet$/ {print $1}')
else
  info "Skipping ethernet autoconnect config (not L242731)."
fi

# ---------------------------------------------------------------------------
# Step 12 — Enable services
# ---------------------------------------------------------------------------

info "Enabling services..."
sudo systemctl enable --now bluetooth 2>/dev/null || true

# Wire gnome-keyring into the TTY login PAM stack so the `login` keyring is
# unlocked with the user's login password at login. Without this, Chrome (via
# libsecret/Secret Service) finds no unlocked keyring, prompts for a new one on
# every launch, and logs the user out of everything when it can't decrypt its
# stored cookies/passwords. `pam_gnome_keyring.so` ships with the gnome-keyring
# package (installed above). Idempotent: only appends if not already present.
info "Wiring gnome-keyring into PAM login stack..."
if ! grep -q "pam_gnome_keyring.so" /etc/pam.d/login; then
  sudo tee /etc/pam.d/login > /dev/null <<'EOF'
#%PAM-1.0

auth       requisite    pam_nologin.so
auth       include      system-local-login
auth       optional     pam_gnome_keyring.so
account    include      system-local-login
session    include      system-local-login
session    optional     pam_gnome_keyring.so auto_start
password   include      system-local-login
password   optional     pam_gnome_keyring.so
EOF
fi

# ---------------------------------------------------------------------------
# Step 12b — SDDM display manager (prometheus family host only)
# ---------------------------------------------------------------------------
# aether and the work laptops keep the tty zsh auto-launch path (hypr.ttyLaunch);
# the family gaming PC needs a graphical login so each family member can pick
# their own account. Config lives in /etc/sddm.conf.d/ so it survives package
# upgrades and overrides the packaged defaults in /usr/lib/sddm/sddm.conf.d/.
if [[ "$(hostname)" == "prometheus" ]]; then
  info "Configuring SDDM display manager for family login (prometheus)..."

  # kwin supplies kwin_wayland, the compositor the Wayland greeter runs in.
  # It also pulls the breeze theme selected by [Theme] Current below, so the
  # family does not need a separate plasma install.
  sudo pacman -S --needed --noconfirm kwin

  sudo mkdir -p /etc/sddm.conf.d
  # Wayland greeter for a Wayland-only desktop; no autologin (everyone gets
  # their own session); kwin_wayland is the compositor SDDM documents for the
  # Wayland greeter. SessionDir is narrowed to the Nyx wrapper below so the
  # greeter shows one working "Hyprland" entry instead of every installed
  # wayland session (some of which have no config on this machine).
  sudo tee /etc/sddm.conf.d/10-wayland.conf > /dev/null <<'EOF'
# Nyx: family login on prometheus.
# Managed by setup/arch/02-install-packages.sh — local edits are overwritten.
[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_SHELL_INTEGRATION=layer-shell

[Theme]
Current=breeze

# Hide the Nix build users (nixbld1..N, shell nologin) from the greeter.
# Filter by shell, not UID: useradd here allocates family accounts above the
# nixbld range (30033+), so a MaximumUid cap would hide them too.
[Users]
HideShells=/sbin/nologin,/usr/bin/nologin,/bin/false,/usr/bin/false

[Wayland]
CompositorCommand=kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1
SessionDir=/usr/local/share/wayland-sessions
EOF

  # SDDM does not start a login shell, so the Nix daemon profile and the
  # home-manager session variables are never sourced. Without them
  # ~/.nix-profile/bin is missing from PATH inside the graphical session and
  # Nix-provided helpers referenced by the Hyprland config (wl-clip-persist,
  # gamepad_idle_inhibit, ...) silently fail. Source the same files the tty
  # launch path relies on, then start Hyprland the same way it does.
  info "Installing Hyprland session wrapper for SDDM..."
  sudo mkdir -p /usr/local/bin /usr/local/share/wayland-sessions
  sudo tee /usr/local/bin/nyx-hyprland-session > /dev/null <<'EOF'
#!/bin/sh
# Nyx Hyprland session entry for SDDM.
# Managed by setup/arch/02-install-packages.sh — local edits are overwritten.
if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi
if [ -e "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
  . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
fi
if command -v start-hyprland >/dev/null 2>&1; then
  exec start-hyprland
fi
exec Hyprland
EOF
  sudo chmod 755 /usr/local/bin/nyx-hyprland-session

  sudo tee /usr/local/share/wayland-sessions/hyprland.desktop > /dev/null <<'EOF'
[Desktop Entry]
Name=Hyprland
Comment=An intelligent dynamic tiling Wayland compositor (Nyx)
Exec=/usr/local/bin/nyx-hyprland-session
Type=Application
DesktopNames=Hyprland
EOF

  # Wire gnome-keyring into SDDM's PAM stack, mirroring the tty `login` stack
  # above. Optional modules appended at the end are still processed, so only
  # the missing lines are added (Arch's packaged /etc/pam.d/sddm already has
  # some of them depending on the sddm release). Without this, Chrome/Steam
  # cannot unlock the login keyring and ask for a new keyring password on
  # every greeter login.
  info "Wiring gnome-keyring into PAM SDDM stack..."
  if [[ -f /etc/pam.d/sddm ]]; then
    if ! grep -qE '^-?auth[[:space:]].*pam_gnome_keyring\.so' /etc/pam.d/sddm; then
      echo "auth     optional  pam_gnome_keyring.so" | sudo tee -a /etc/pam.d/sddm > /dev/null
    fi
    if ! grep -qE '^-?session[[:space:]].*pam_gnome_keyring\.so auto_start' /etc/pam.d/sddm; then
      echo "session  optional  pam_gnome_keyring.so auto_start" | sudo tee -a /etc/pam.d/sddm > /dev/null
    fi
    if ! grep -qE '^-?password[[:space:]].*pam_gnome_keyring\.so' /etc/pam.d/sddm; then
      echo "password optional  pam_gnome_keyring.so" | sudo tee -a /etc/pam.d/sddm > /dev/null
    fi
  else
    warn "/etc/pam.d/sddm is missing — keyring auto-unlock unavailable at the greeter"
  fi

  # graphical.target now waits on SDDM (hypr.ttyLaunch is false on this host in
  # system/arch/hosts/prometheus/default.nix; re-run home-manager to apply it).
  info "Enabling sddm.service..."
  sudo systemctl enable sddm.service
  sudo systemctl set-default graphical.target
  echo ""
  echo "  SDDM is enabled. Reboot (or 'sudo systemctl start sddm') to reach the"
  echo "  family login. Create family accounts manually with useradd/passwd."
  echo ""
else
  info "Skipping SDDM setup (not prometheus)."
fi

# Vial udev rule — grants user access to /dev/hidraw for any Vial-firmware keyboard
# Mirrors the NixOS module at system/shared/modules/system/vial/default.nix.
# The serial substring "vial:f64c2b3c" is the standard Vial magic, not a per-board id.
#
# Filename is 60-* (not 99-*) so it precedes systemd's 73-seat-late.rules — that rule
# only runs the `uaccess` builtin for devices whose TAG is already set when it fires.
# GROUP is `plugdev` (matching the rtl-sdr convention already used on Arch) rather
# than `users`, since Arch doesn't put regular users in `users` by default.
info "Ensuring plugdev group exists (needed by vial + rtl-sdr rules)..."
if ! getent group plugdev &>/dev/null; then
  sudo groupadd plugdev
fi
if ! groups "$USER" | grep -q '\bplugdev\b'; then
  info "Adding '$USER' to plugdev group..."
  sudo usermod -aG plugdev "$USER"
  warn "Group change takes effect after logout/login."
fi

info "Installing Vial udev rule..."
sudo rm -f /etc/udev/rules.d/99-vial.rules
sudo tee /etc/udev/rules.d/60-vial.rules > /dev/null <<'EOF'
# Vial user access to /dev/hidraw
KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{serial}=="*vial:f64c2b3c*", MODE="0660", GROUP="plugdev", TAG+="uaccess", TAG+="udev-acl"
EOF
sudo udevadm control --reload-rules
sudo udevadm trigger

# ROG Falchion Ace 75 HE udev rule — grants user access to /dev/hidraw so ASUS
# Gear Link (WebHID, Chromium-only) can reach the keyboard for RGB / hall-effect
# config on Linux. Matched by vendor:product (0b05:1c7d) since the board has no
# distinctive serial. Reuses the plugdev group + 60-* + uaccess pattern from the
# Vial rule above (plugdev is already ensured to exist by that block).
info "Installing ROG Falchion Ace 75 HE udev rule..."
sudo rm -f /etc/udev/rules.d/99-falchion-he.rules
sudo tee /etc/udev/rules.d/60-falchion-he.rules > /dev/null <<'EOF'
# ROG Falchion Ace 75 HE user access to /dev/hidraw (Gear Link / WebHID)
KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="0b05", ATTRS{idProduct}=="1c7d", MODE="0660", GROUP="plugdev", TAG+="uaccess", TAG+="udev-acl"
EOF
sudo udevadm control --reload-rules
# Scoped change trigger: a bare `udevadm trigger` does not reliably re-apply
# rules to an already-bound hidraw device, so target the subsystem explicitly.
sudo udevadm trigger --subsystem-match=hidraw --action=change

# ---------------------------------------------------------------------------
# Step 13 — SDR
# ---------------------------------------------------------------------------

if [[ "$INSTALL_SDR" == "y" ]]; then
  info "Installing SDR packages..."
  sudo pacman -S --needed --noconfirm rtl-sdr gqrx inspectrum
  info "Installing SDR AUR packages..."
  _SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
  _PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig
  PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --needed --noconfirm sdrpp hamradio-menus
  # rtl-sdr udev rules grant access via the plugdev group — create and add user if needed
  if ! getent group plugdev &>/dev/null; then
    info "Creating plugdev group..."
    sudo groupadd plugdev
  fi
  if groups "$USER" | grep -q plugdev; then
    info "User '$USER' already in plugdev group."
  else
    info "Adding '$USER' to plugdev group for RTL-SDR hardware access..."
    sudo usermod -aG plugdev "$USER"
    warn "Group change takes effect after logout/login."
  fi
fi

# ---------------------------------------------------------------------------
# Step 14 — Docker (interactive only)
# ---------------------------------------------------------------------------

if [[ "$INSTALL_DOCKER" == "y" ]]; then
  info "Installing Docker and Docker Compose..."
  sudo pacman -S --needed --noconfirm docker docker-compose

  sudo systemctl enable --now docker

  if groups "$USER" | grep -q docker; then
    info "User '$USER' already in docker group."
  else
    info "Adding '$USER' to docker group..."
    sudo usermod -aG docker "$USER"
    warn "Group change takes effect after logout/login."
  fi
fi

# ---------------------------------------------------------------------------
# Step 15 — 3D printing (interactive only)
# ---------------------------------------------------------------------------
# Bambu Studio is the slicer — cloud features (device list, print history,
# firmware pushes) and LAN-only network slicing to the P2S. OpenSCAD is the
# script-based CAD modeler for authoring parametric parts to slice. Network
# slicing (LAN-only mode on the P2S) needs no extra driver: the slicer talks
# MQTT/HTTPS directly to the printer.

if [[ "$INSTALL_3DPRINTING" == "y" ]]; then
  info "Installing 3D printing tools (Bambu Studio + OpenSCAD)..."
  _SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
  _PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig
  PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --needed --noconfirm \
    bambu-studio \
    openscad
fi

# ---------------------------------------------------------------------------
# Step 15b — OpenRGB (aether only)
# ---------------------------------------------------------------------------
# openrgb-git tracks upstream for newer device support. It provides/conflicts
# with the repo `openrgb`, and --noconfirm answers the conflict prompt "no",
# so remove the repo package first. i2c-dev is needed for SMBus RAM/motherboard
# RGB; the package's udev rules cover USB/HID devices. It tracks HEAD, but is
# only installed/updated when the build succeeds, so a broken upstream HEAD
# keeps the last working build rather than downgrading or uninstalling.

if [[ "$(hostname)" == "aether" ]]; then
  info "Building openrgb-git..."
  _SYSPATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
  _PKGCFG=/usr/lib/pkgconfig:/usr/share/pkgconfig

  # Build only (--mflags --noinstall). Install only after the build succeeds,
  # so a broken upstream HEAD never leaves the host without OpenRGB and never
  # clobbers a working openrgb-git. When openrgb-git is already installed and
  # HEAD hasn't moved, yay --needed skips the build and we keep the package.
  if PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --needed --noconfirm \
       --answerclean None --answerdiff None --mflags "--noinstall" openrgb-git; then
    _pkg=$(ls -t ~/.cache/yay/openrgb-git/openrgb-git-*.pkg.tar.* 2>/dev/null | head -1)
  else
    _pkg=""
  fi

  if [[ -n "$_pkg" ]] && pacman -Qp "$_pkg" &>/dev/null; then
    _pkg_ver=$(pacman -Qp "$_pkg" | awk '{print $2}')
    _inst_ver=$(pacman -Q openrgb-git 2>/dev/null | awk '{print $2}')
    if [[ "$_pkg_ver" != "$_inst_ver" ]]; then
      pacman -Q openrgb &>/dev/null && sudo pacman -Rdd --noconfirm openrgb
      sudo pacman -U --noconfirm "$_pkg"
      info "openrgb-git installed ($_pkg_ver)."
    else
      info "openrgb-git already up to date ($_inst_ver)."
    fi
  elif pacman -Q openrgb-git &>/dev/null; then
    warn "openrgb-git build failed (upstream HEAD broken?) — keeping existing openrgb-git."
  else
    warn "openrgb-git build failed (upstream HEAD broken?) — falling back to repo openrgb."
    pacman -Q openrgb &>/dev/null || sudo pacman -S --needed --noconfirm openrgb
  fi

  # Effects plugin (effects engine, audio visualizer, shaders, ambient light).
  # The release package builds the release_1.1 tag for OpenRGB's Plugin API v5
  # and installs to /usr/lib/openrgb/plugins, where OpenRGB scans on startup.
  # openrgb-git provides `openrgb`, so the AUR dependency does not pull the
  # repo package. A broken build must not abort provisioning or remove a
  # working plugin, so failures only warn.
  if PKG_CONFIG_PATH="$_PKGCFG" PATH="$_SYSPATH" yay -S --needed --noconfirm \
       --answerclean None --answerdiff None openrgb-plugin-effects; then
    info "openrgb-plugin-effects installed."
  elif pacman -Q openrgb-plugin-effects &>/dev/null; then
    warn "openrgb-plugin-effects build failed — keeping existing plugin."
  else
    warn "openrgb-plugin-effects build failed — effects plugin unavailable."
  fi
  # The plugin's legacy-profile migration iterates this directory on every
  # start and logs an exception when it is missing. It never creates it itself.
  mkdir -p "$HOME/.config/OpenRGB/plugins/settings/effect-profiles"

  echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
  sudo modprobe i2c-dev 2>/dev/null || true
  sudo udevadm control --reload-rules
  sudo udevadm trigger
else
  info "Skipping OpenRGB (not aether)."
fi

# ---------------------------------------------------------------------------
# Step 16 — System tuning (always runs, idempotent)
# ---------------------------------------------------------------------------
# Microcode, zram swap, VM sysctls, OOM handling, TRIM through LUKS, and
# snapper. Every change checks current state first, so --sync re-runs are
# no-ops once a host is converged.

info "Applying system tuning..."
_REBUILD_INITRAMFS=false

# --- CPU microcode (early-loaded via the mkinitcpio `microcode` hook) ---
case "$(grep -m1 '^vendor_id' /proc/cpuinfo | awk '{print $3}')" in
  GenuineIntel) _UCODE=intel-ucode ;;
  AuthenticAMD) _UCODE=amd-ucode ;;
  *)            _UCODE="" ;;
esac
if [[ -n "$_UCODE" ]] && ! pacman -Q "$_UCODE" &>/dev/null; then
  info "Installing $_UCODE..."
  sudo pacman -S --needed --noconfirm "$_UCODE"
  _REBUILD_INITRAMFS=true
fi
if ! grep -qE '^HOOKS=\(.*\bmicrocode\b' /etc/mkinitcpio.conf; then
  info "Adding microcode hook to mkinitcpio..."
  sudo sed -i -E '/^HOOKS=\(/s/\bautodetect\b/autodetect microcode/' /etc/mkinitcpio.conf
  _REBUILD_INITRAMFS=true
fi
if [[ "$_REBUILD_INITRAMFS" == true ]]; then
  info "Rebuilding initramfs..."
  sudo mkinitcpio -P
fi

# --- TRIM through dm-crypt ---
# btrfs auto-enables discard=async on SSDs, but only if dm-crypt passes
# discards through. The free-space-pattern leak is an accepted trade-off.
# Only touches legacy `cryptdevice=` entries (busybox encrypt hook); sd-encrypt
# entries carry `discard` in rd.luks.options instead.
for _entry in /boot/loader/entries/*.conf; do
  [[ -f "$_entry" ]] || continue
  if grep -qE 'cryptdevice=[^ :]+:[^ :]+( |$)' "$_entry"; then
    info "Enabling allow-discards in $(basename "$_entry")..."
    sudo cp "$_entry" "${_entry}.bak"
    sudo sed -i -E 's/(cryptdevice=[^ :]+:[^ :]+)( |$)/\1:allow-discards\2/' "$_entry"
  fi
done
sudo systemctl enable --now fstrim.timer

# --- zram swap ---
sudo pacman -S --needed --noconfirm zram-generator
if [[ ! -f /etc/systemd/zram-generator.conf ]]; then
  info "Configuring zram swap (zstd, RAM/2)..."
  sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
swap-priority = 100
EOF
  sudo systemctl daemon-reload
  sudo systemctl start systemd-zram-setup@zram0.service
fi

# --- VM / kernel sysctls ---
# zram-tuned values from the Arch wiki (swap is cheap, so prefer it over
# dropping page cache; no readahead clustering on a RAM-backed device).
# split_lock_mitigate=0 stops the kernel from throttling games (Steam, Proton)
# that trigger split-lock traps — same default as SteamOS.
sudo rm -f /etc/sysctl.d/99-swappiness.conf  # legacy swappiness=10, wrong for zram
sudo tee /etc/sysctl.d/90-nyx-tuning.conf >/dev/null <<'EOF'
vm.swappiness = 180
vm.page-cluster = 0
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
kernel.split_lock_mitigate = 0
EOF
sudo sysctl --quiet --system

# --- OOM handling ---
sudo systemctl enable --now systemd-oomd.service

# --- Intel iGPU drivers: VA-API (QuickSync for OBS) + Vulkan (ANV) ---
# Without vulkan-intel, packages that depend on `vulkan-driver` (steam) let
# pacman pick nvidia-utils as the provider, leaving no usable Vulkan device —
# Proton/DXVK games then die right after the shader pre-compile step.
if lspci | grep -iE '(vga|display).*intel' >/dev/null; then
  sudo pacman -S --needed --noconfirm intel-media-driver vulkan-intel
  if grep -q '^\[multilib\]' /etc/pacman.conf; then
    sudo pacman -S --needed --noconfirm lib32-vulkan-intel
  fi
fi

# --- AMD dGPU tuning (LACT: fan curves / power limits / undervolt via lactd) ---
if lspci | grep -iE '(vga|display).*(amd|ati)' >/dev/null; then
  sudo pacman -S --needed --noconfirm lact
  sudo systemctl enable --now lactd.service
fi

# --- VA-API diagnostics (vainfo) for any GPU with a VA-API driver ---
if lspci | grep -iE '(vga|display).*(intel|amd|ati)' >/dev/null; then
  sudo pacman -S --needed --noconfirm libva-utils
fi

# --- snapper (root only, when the @snapshots layout from 01-install.sh exists) ---
if [[ "$(findmnt -n -o FSTYPE /)" == btrfs ]] \
   && findmnt -n /.snapshots &>/dev/null \
   && [[ ! -f /etc/snapper/configs/root ]]; then
  info "Setting up snapper for / ..."
  sudo pacman -S --needed --noconfirm snapper snap-pac
  # create-config wants to create /.snapshots as a nested subvolume; swap it
  # back out for the flat @snapshots subvolume mounted by fstab.
  sudo umount /.snapshots
  sudo rmdir /.snapshots
  sudo snapper --no-dbus -c root create-config /
  sudo btrfs subvolume delete /.snapshots
  sudo mkdir /.snapshots
  sudo mount /.snapshots
  sudo chmod 750 /.snapshots
  # /nix lives in @, so keep retention short to avoid pinning GC'd store paths.
  sudo snapper --no-dbus -c root set-config \
    TIMELINE_LIMIT_HOURLY=5 TIMELINE_LIMIT_DAILY=7 \
    TIMELINE_LIMIT_WEEKLY=0 TIMELINE_LIMIT_MONTHLY=0 TIMELINE_LIMIT_YEARLY=0 \
    NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5
  sudo systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
fi

# --- boot rollback: kernel backup inside @, snapshot boot entries, nyx-rollback ---
# /boot is a separate ESP, so snapshots don't contain the kernel. The hook keeps
# a matching copy in /.bootbackup (inside @) and adds systemd-boot entries for
# the newest snapshots; nyx-rollback makes a chosen snapshot the new root.
if [[ -f /etc/snapper/configs/root ]] && [[ -d /boot/loader/entries ]]; then
  _HOOK_SRC="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/hooks"
  sudo install -Dm755 "${_HOOK_SRC}/nyx-boot-backup" /usr/local/bin/nyx-boot-backup
  sudo install -Dm755 "${_HOOK_SRC}/nyx-rollback" /usr/local/bin/nyx-rollback
  sudo install -Dm644 "${_HOOK_SRC}/nyx-boot-backup.hook" /etc/pacman.d/hooks/95-nyx-boot-backup.hook
  if [[ ! -d /.bootbackup ]]; then
    info "Creating baseline snapshot with boot backup..."
    sudo /usr/local/bin/nyx-boot-backup
    sudo snapper -c root create -t single -d "nyx boot rollback baseline"
  fi
  sudo /usr/local/bin/nyx-boot-backup
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

sudo rm -f "${_NYX_SUDOERS}"
trap - EXIT

if [[ "$SYNC_MODE" == false ]]; then
  echo ""
  echo "============================================================"
  echo "  Packages installed!"
  echo "============================================================"
  echo ""
  echo "  Next step — bootstrap Nix and home-manager:"
  echo ""
  echo "    curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/03-setup-nix.sh"
  echo "    chmod +x 03-setup-nix.sh"
  echo "    ./03-setup-nix.sh"
  echo ""
  echo "============================================================"
else
  info "Package sync complete."
fi
