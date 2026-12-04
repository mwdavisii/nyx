# Arch Linux Install Guide

Three-phase setup: **01-install.sh** builds a minimal bootable system from archiso, **02-install-packages.sh** installs all desktop packages, **03-setup-nix.sh** bootstraps Nix and home-manager.

## Prerequisites

- Arch Linux ISO booted (UEFI mode)
- Internet connection (ethernet or `iwctl` for WiFi)
- Target disk identified (run `lsblk` to check)

## Phase 1 — System Install (from archiso)

### Connect to the internet

Wired connections should work automatically. For WiFi:

```bash
iwctl
# Inside iwctl:
station wlan0 scan
station wlan0 get-networks
station wlan0 connect "SSID"
exit
```

Verify connectivity:

```bash
ping -c 3 archlinux.org
```

### Run the installer

```bash
curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/01-install.sh
chmod +x 01-install.sh
./01-install.sh
```

The script will prompt for:

| Prompt | Notes |
|---|---|
| Target disk | Selected by number from a list — **this disk will be wiped** |
| Hostname | Machine hostname — defaults to `L242731`, press enter to accept |
| Username | Your Linux username — defaults to `mdavis67`, press enter to accept |
| LUKS passphrase | Disk encryption password — entered on every boot until TPM2 auto-unlock is enrolled (see below) |
| Root password | For the root account |
| User password | For your user account |
| Final confirmation | Type `YES` to proceed |

All prompts are collected before any destructive action.

### What the installer does

1. **Partitions** the disk (GPT):
   - 512 MB EFI System Partition (FAT32, `/boot`)
   - Remaining space as LUKS2-encrypted Btrfs root (`/`)
2. **Creates Btrfs subvolumes** with zstd compression:
   - `@` mounted at `/`
   - `@home` mounted at `/home`
   - `@snapshots` mounted at `/.snapshots`
3. **Pacstraps** a minimal base system (base, linux, linux-firmware, btrfs-progs, CPU microcode, sudo, vim, git, curl, zsh, base-devel, networkmanager)
4. **Configures** timezone (America/Chicago), locale (en_US.UTF-8), hostname (defaults to L242731)
5. **Sets up** a systemd-based initramfs (`systemd`, `sd-encrypt`, `microcode` hooks)
6. **Installs** systemd-boot with an entry that unlocks the encrypted root via `rd.luks.*` (`discard` so TRIM reaches the SSD; `tpm2-device=auto` so an enrolled TPM unlocks it)
7. **Creates** user `mdavis67` (wheel group, sudo access)
8. **Enables** NetworkManager

### After install completes

```bash
reboot
```

Remove the installation media when prompted. The system will ask for your LUKS passphrase, then drop you to a **TTY login prompt**.

### TPM2 auto-unlock (optional)

To stop typing the LUKS passphrase at boot, enroll the TPM into a spare LUKS
keyslot. The passphrase stays as a fallback. Requires Secure Boot to be on
(PCR 7 binds the key to the Secure Boot state — if it is disabled or its keys
change, the TPM refuses and you are prompted for the passphrase):

```bash
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/<luks-partition>
# add --tpm2-with-pin=yes to require a short PIN instead
```

Re-enroll after changing Secure Boot keys or BIOS settings that affect PCR 7:

```bash
sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 /dev/<luks-partition>
```

Trade-off: the initramfs on the ESP is not signed, so an attacker with
physical access could replace it to capture the unsealed key. It still
protects a removed or discarded drive.

**Migrating a host installed with the old busybox `encrypt` hook:** switch
`HOOKS` to `(base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt btrfs filesystems fsck)`,
run `sudo mkinitcpio -P`, and in `/boot/loader/entries/arch.conf` prepend
`rd.luks.name=<UUID>=cryptroot rd.luks.options=<UUID>=tpm2-device=auto,discard`
to `options`. Keep the old `cryptdevice=` param alongside it so snapshot boot
entries that still carry an old `encrypt` initramfs can unlock.

## Phase 2 — Desktop Packages (after first login)

Login as your user at the TTY prompt.

### Reconnect to WiFi

The archiso connection does not carry over. Use NetworkManager (already installed and running):

```bash
sudo nmtui
```

Navigate to **Activate a connection**, select your network, enter the passphrase, then **Back** and quit. Verify with `ping -c 3 archlinux.org`.

> Note: `iwctl` is only available on the Arch ISO. The installed system uses `nmtui` / `nmcli` instead.

### Install packages

```bash
curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/02-install-packages.sh
chmod +x 02-install-packages.sh
./02-install-packages.sh
```

The script will prompt for optional extras:

| Prompt | Notes |
|---|---|
| AMD gaming | Mesa, Vulkan, Steam, Lutris, ES-DE, 32-bit libs (enables multilib) |
| Security tools | CrowdStrike Falcon, Cisco Secure Client |
| Cloudflare WARP | DNS/VPN client |

### What 02-install-packages.sh does

1. **Installs yay** — AUR helper (can't build packages as root in chroot, so this runs post-boot)
2. **Core desktop packages** — Hyprland, PipeWire, Bluetooth, fonts, terminals, file manager, Wayland utilities, etc.
3. **AMD gaming** (optional) — enables multilib, installs Mesa/Vulkan/Steam/Lutris
4. **AUR packages** — Claude Code, Claude Desktop, kmonad-bin, swww, nwg-displays
5. **Security tools** (optional) — CrowdStrike Falcon, Cisco Secure Client
6. **Cloudflare WARP** (optional) — DNS/VPN via AUR
7. **Enables** bluetooth service
8. **System tuning** (always, including `--sync`) — CPU microcode + `microcode` hook, `allow-discards` on the LUKS boot entry + `fstrim.timer`, zram swap (zstd, RAM/2), zram-tuned VM sysctls and `kernel.split_lock_mitigate=0` (`/etc/sysctl.d/90-nyx-tuning.conf`), `systemd-oomd`, `intel-media-driver` on Intel iGPUs, `lact` + `lactd` on AMD GPUs, `libva-utils` (`vainfo`), and snapper for `/` on the `@snapshots` layout

This script is idempotent — safe to re-run at any time. It uses `--needed` to skip already-installed packages. It also runs automatically (in `--sync` mode, core packages only) via `./switch.sh`.

## Phase 3 — Nix & Home-Manager Bootstrap

```bash
curl -LO https://raw.githubusercontent.com/mwdavisii/nyx/main/setup/arch/03-setup-nix.sh
chmod +x 03-setup-nix.sh
./03-setup-nix.sh
```

### What 03-setup-nix.sh does

1. **Installs Nix** — via the Determinate Systems installer
2. **Clones nyx repo** — tries SSH first, falls back to HTTPS if keys aren't set up
3. **Clears bash skeleton files** — removes `~/.bashrc`, `~/.bash_profile`, etc. before home-manager switch to avoid collisions
4. **Runs home-manager switch** — applies the flake configuration for your hostname

### After bootstrap completes

- Reboot: `sudo reboot`
- On every subsequent boot: LUKS passphrase → TTY login prompt → enter credentials → Hyprland launches automatically (on `prometheus`, an SDDM graphical login replaces the TTY step — see below)

## Prometheus — family gaming PC

`prometheus` is the exception to the TTY auto-launch flow:

- `hypr.ttyLaunch` is `false` in `system/arch/hosts/prometheus/default.nix`; SDDM
  provides the graphical login so each family member picks their own account.
- `02-install-packages.sh` treats gaming as non-optional there: it skips the
  gaming prompts and always installs the AMD/Mesa/Vulkan + Steam/Lutris/gamemode/
  ES-DE set (multilib included), including in `--sync` runs.
- The same script installs the SDDM stack (`sddm`, Qt6 greeter modules, `kwin`
  for the Wayland greeter), writes `/etc/sddm.conf.d/10-wayland.conf`, installs
  the `/usr/local/bin/nyx-hyprland-session` wrapper (so Nix/home-manager
  environment is present inside the session), wires gnome-keyring into
  `/etc/pam.d/sddm`, and enables `sddm.service`.
- Add family accounts manually (they are not managed by this repo):

  ```bash
  sudo useradd -m -c "<Name>" -s /bin/zsh -G video,audio,network,storage,input,plugdev,uinput,games <name>
  sudo passwd <name>
  ```

  Do **not** add family accounts to `wheel` (it grants full sudo). They don't
  need it: `family-switch.sh` activates their home-manager profile from the
  admin account, and each account owns its own `~/.local/state/nix` profile.

  Shared game storage lives on the games disk at `/mnt/games` (not under the
  admin's 0700 home, which other accounts can't traverse). It is setgid
  `games` with default ACLs so anything one account installs stays writable by
  the others; add Steam/Heroic library folders there. One-time setup:

  ```bash
  # /etc/fstab: UUID=<games-disk> /mnt/games ext4 defaults,noatime,nofail,x-systemd.device-timeout=5s 0 2
  sudo chgrp games /mnt/games && sudo chmod 2775 /mnt/games
  sudo setfacl -m g:games:rwx -d -m g:games:rwx -d -m u::rwx -d -m o::rx /mnt/games
  sudo gpasswd -a <admin> games
  ```

  SDDM will list them on next boot. Each family account has its own standalone
  home-manager configuration built from this flake (`prometheus-<name>`, using
  the shared module `system/arch/hosts/prometheus-family` and the
  `home/shared/profiles/family-desktop.nix` profile). Those configurations are
  activated by the admin account — children do not run home-manager themselves.
  The SDDM `nyx-hyprland-session` wrapper sources each user's
  `hm-session-vars.sh`, so the per-user Nix environment is present inside the
  Hyprland + ambxst session.

## Ongoing Use

```bash
cd ~/code/nyx
./switch.sh
```

`switch.sh` automatically runs `02-install-packages.sh --sync` (core packages, no prompts) before `home-manager switch` on Arch, so new system packages are picked up on every switch.

On prometheus, rebuild the family accounts from the same checkout with:

```bash
cd ~/code/nyx
./family-switch.sh                 # every prometheus-* config
./family-switch.sh prometheus-henry  # just one
```

It builds each `prometheus-<name>` activation package and runs it as that account (pass `prometheus-*` attrs to limit the run).

To add optional packages interactively (AMD gaming, security tools, WARP):

```bash
cd ~/code/nyx
setup/arch/02-install-packages.sh
```

## Disk Layout Reference

```
/dev/nvme0n1 (or /dev/sdX)
├── p1  512M  EFI System Partition  → /boot  (FAT32)
└── p2  rest  LUKS2 container       → cryptroot
                └── Btrfs (compress=zstd,noatime,space_cache=v2)
                    ├── @           → /
                    ├── @home       → /home
                    └── @snapshots  → /.snapshots
```
