#!/usr/bin/env bash
# =============================================================================
# Nyx Arch Linux installer — run from archiso live environment
# =============================================================================
# Full disk install with LUKS2 encryption, Btrfs, and systemd-boot.
#
# Usage (from archiso):
#   curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/01-install.sh
#   chmod +x 01-install.sh
#   ./01-install.sh
#
# After reboot, login as mdavis67 and run 02-install-packages.sh to install
# desktop packages, then 03-setup-nix.sh to finish Nix/home-manager setup.
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
HOSTNAME="L242731"
USERNAME=""
TIMEZONE="America/Chicago"
LOCALE="en_US.UTF-8"
CRYPT_NAME="cryptroot"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()  { echo "==> $*"; }
warn()  { echo "WARNING: $*" >&2; }
die()   { echo "FATAL: $*" >&2; exit 1; }

prompt_password() {
  local desc="$1" pw pw2
  while true; do
    read -rsp "Enter $desc: " pw; echo >&2
    read -rsp "Confirm $desc: " pw2; echo >&2
    if [[ "$pw" == "$pw2" ]]; then
      echo "$pw"
      return
    fi
    echo "Passwords do not match. Try again." >&2
  done
}

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
[[ "$(id -u)" -eq 0 ]] || die "Must run as root (from archiso)."
[[ -d /run/archiso ]] || warn "Not running from archiso — proceed with caution."

# ---------------------------------------------------------------------------
# Interactive prompts — collect everything before any destructive action
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Nyx Arch Linux Installer"
echo "============================================================"
echo ""

# Disk selection
info "Available disks:"
echo ""
mapfile -t DISKS < <(lsblk -d -o NAME,SIZE,MODEL --noheadings | grep -v "loop")
for i in "${!DISKS[@]}"; do
  printf "  [%d] %s\n" "$((i+1))" "${DISKS[$i]}"
done
echo ""
while true; do
  read -rp "Select disk number [1-${#DISKS[@]}]: " DISK_NUM
  if [[ "$DISK_NUM" =~ ^[0-9]+$ ]] && (( DISK_NUM >= 1 && DISK_NUM <= ${#DISKS[@]} )); then
    TARGET_DISK="/dev/$(echo "${DISKS[$((DISK_NUM-1))]}" | awk '{print $1}')"
    break
  fi
  echo "  Invalid selection. Enter a number between 1 and ${#DISKS[@]}."
done
[[ -b "$TARGET_DISK" ]] || die "Not a valid block device: $TARGET_DISK"

# Hostname
echo ""
read -rp "Hostname [$HOSTNAME]: " hostname_input
HOSTNAME="${hostname_input:-$HOSTNAME}"

# Username
echo ""
read -rp "Username [mdavis67]: " username_input
USERNAME="${username_input:-mdavis67}"

# Passwords
echo ""
LUKS_PASS=$(prompt_password "LUKS encryption passphrase")
ROOT_PASS=$(prompt_password "root password")
USER_PASS=$(prompt_password "password for $USERNAME")

# Final confirmation
echo ""
echo "============================================================"
echo "  WARNING: This will ERASE ALL DATA on $TARGET_DISK"
echo "============================================================"
echo ""
echo "  Disk:      $TARGET_DISK"
echo "  Hostname:  $HOSTNAME"
echo "  User:      $USERNAME"
echo "  Timezone:  $TIMEZONE"
echo ""
read -rp "Type YES to continue: " CONFIRM
[[ "$CONFIRM" == "YES" ]] || die "Aborted by user."

# ---------------------------------------------------------------------------
# Partition names — handle NVMe vs SATA naming
# ---------------------------------------------------------------------------
if [[ "$TARGET_DISK" == *nvme* ]] || [[ "$TARGET_DISK" == *mmcblk* ]]; then
  PART_EFI="${TARGET_DISK}p1"
  PART_ROOT="${TARGET_DISK}p2"
else
  PART_EFI="${TARGET_DISK}1"
  PART_ROOT="${TARGET_DISK}2"
fi

# ===========================================================================
# Phase 1 — Partitioning & Encryption (archiso)
# ===========================================================================

info "Wiping and partitioning $TARGET_DISK..."
sgdisk --zap-all "$TARGET_DISK"
sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI" "$TARGET_DISK"
sgdisk -n 2:0:0     -t 2:8309 -c 2:"cryptroot" "$TARGET_DISK"
partprobe "$TARGET_DISK"
sleep 1

info "Formatting EFI partition ($PART_EFI)..."
mkfs.fat -F32 "$PART_EFI"

info "Creating LUKS2 container on $PART_ROOT..."
echo -n "$LUKS_PASS" | cryptsetup luksFormat --type luks2 "$PART_ROOT" -

info "Opening LUKS container..."
echo -n "$LUKS_PASS" | cryptsetup open --key-file - "$PART_ROOT" "$CRYPT_NAME"

info "Formatting root filesystem (btrfs)..."
mkfs.btrfs -f "/dev/mapper/$CRYPT_NAME"

info "Creating btrfs subvolumes..."
mount "/dev/mapper/$CRYPT_NAME" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@snapshots
umount /mnt

info "Mounting subvolumes..."
BTRFS_OPTS="compress=zstd,noatime,space_cache=v2"
mount -o "subvol=@,$BTRFS_OPTS" "/dev/mapper/$CRYPT_NAME" /mnt
mkdir -p /mnt/{home,.snapshots,boot}
mount -o "subvol=@home,$BTRFS_OPTS" "/dev/mapper/$CRYPT_NAME" /mnt/home
mount -o "subvol=@snapshots,$BTRFS_OPTS" "/dev/mapper/$CRYPT_NAME" /mnt/.snapshots
mount "$PART_EFI" /mnt/boot

# ===========================================================================
# Phase 2 — Pacstrap
# ===========================================================================

info "Initializing pacman keyring..."
pacman-key --init
pacman-key --populate archlinux

info "Installing minimal base system via pacstrap..."

case "$(grep -m1 '^vendor_id' /proc/cpuinfo | awk '{print $3}')" in
  GenuineIntel) UCODE=intel-ucode ;;
  AuthenticAMD) UCODE=amd-ucode ;;
  *)            UCODE="" ;;
esac

pacstrap /mnt \
  base linux linux-firmware btrfs-progs ${UCODE} \
  sudo vim git curl zsh base-devel \
  networkmanager

# ===========================================================================
# Phase 3 — Generate fstab
# ===========================================================================

info "Generating fstab..."
genfstab -U /mnt >> /mnt/etc/fstab

# ===========================================================================
# Phase 4 — Chroot configuration
# ===========================================================================

info "Entering chroot for system configuration..."

# Grab the LUKS partition UUID before entering chroot
LUKS_UUID=$(blkid -s UUID -o value "$PART_ROOT")

arch-chroot /mnt /bin/bash <<CHROOT_EOF
set -euo pipefail

# --- Timezone ---
ln -sf /usr/share/zoneinfo/${TIMEZONE} /etc/localtime
hwclock --systohc

# --- Locale ---
sed -i 's/^#${LOCALE}/${LOCALE}/' /etc/locale.gen
locale-gen
echo "LANG=${LOCALE}" > /etc/locale.conf

# --- Hostname ---
echo "${HOSTNAME}" > /etc/hostname

# --- mkinitcpio — systemd-based initramfs with sd-encrypt ---
# sd-encrypt (not the busybox `encrypt` hook) is required for TPM2 auto-unlock
# via systemd-cryptenroll; see setup/arch/README.md "TPM2 auto-unlock".
# The microcode hook early-loads the ucode package.
sed -i 's/^HOOKS=.*/HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt btrfs filesystems fsck)/' /etc/mkinitcpio.conf
mkinitcpio -P

# --- systemd-boot ---
bootctl install

mkdir -p /boot/loader/entries

cat > /boot/loader/loader.conf <<LOADER
default arch.conf
timeout 3
console-mode max
editor  no
LOADER

cat > /boot/loader/entries/arch.conf <<ENTRY
title   Arch Linux
linux   /vmlinuz-linux
initrd  /initramfs-linux.img
options rd.luks.name=${LUKS_UUID}=${CRYPT_NAME} rd.luks.options=${LUKS_UUID}=tpm2-device=auto,discard root=/dev/mapper/${CRYPT_NAME} rootflags=subvol=@ rw
ENTRY

# --- Root password ---
echo "root:${ROOT_PASS}" | chpasswd

# --- Create user ---
useradd -m -G wheel -s /bin/zsh ${USERNAME}
echo "${USERNAME}:${USER_PASS}" | chpasswd

# --- Sudoers ---
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# --- kmonad prerequisites ---
# Create uinput group (for /dev/uinput access)
groupadd -rf uinput
# Add user to input and uinput groups
usermod -aG input,uinput ${USERNAME}
# udev rule so GROUP="uinput" owns /dev/uinput at boot
cat > /etc/udev/rules.d/40-uinput.rules << 'UDEVRULES'
KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"
UDEVRULES
# Load uinput kernel module at boot
echo "uinput" > /etc/modules-load.d/uinput.conf

# --- Enable services (no --now, system isn't booted yet) ---
systemctl enable NetworkManager

CHROOT_EOF

# ===========================================================================
# Phase 5 — Cleanup
# ===========================================================================

info "Unmounting filesystems..."
umount -R /mnt

info "Closing LUKS container..."
cryptsetup close "$CRYPT_NAME"

# ===========================================================================
# Done
# ===========================================================================

echo ""
echo "============================================================"
echo "  Installation complete!"
echo "============================================================"
echo ""
echo "  1. Remove the installation media"
echo "  2. Reboot:  reboot"
echo "  3. Unlock the disk with your LUKS passphrase"
echo "  4. Login as: $USERNAME"
echo "  5. Install desktop packages:"
echo ""
echo "     curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/02-install-packages.sh"
echo "     chmod +x 02-install-packages.sh"
echo "     ./02-install-packages.sh"
echo ""
echo "  6. Then bootstrap Nix and home-manager:"
echo ""
echo "     curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/03-setup-nix.sh"
echo "     chmod +x 03-setup-nix.sh"
echo "     ./03-setup-nix.sh"
echo ""
echo "============================================================"
