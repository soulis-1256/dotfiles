# soulis-1256 / dotfiles

Modern, minimal, and keyboard-driven desktop configuration on **CachyOS / Arch Linux**.

---

## System Stack

- **OS:** CachyOS (Arch Linux based)
- **Window Manager:** [Hyprland](https://hyprland.org) (Lua configuration format)
- **Desktop Shell:** [Dux](https://github.com/duxlabs-dev/dux-shell) 2.2.1 (`dms`), the stock shell. Quickshell runs the UI that `dms` unpacks from the binary.
- **Dynamic Theming:** [Matugen](https://github.com/InioX/matugen) (Material You color generation)
- **Terminal:** [Ghostty](https://ghostty.org)
- **Shell:** Fish
- **Secret Service:** [oo7](https://github.com/linux-credentials/oo7) (`oo7-daemon` + `pam_oo7.so`)
- **Dotfiles Manager:** GNU Stow (Packages Architecture)

---

## Multi-Machine Package Architecture

The repository is modularized into **Stow Packages** so shared utilities remain synchronized while machine-specific setups (Desktop vs. Laptop) stay completely independent:

```text
dotfiles/
├── common/                             # SHARED ACROSS ALL MACHINES
│   ├── .config/
│   │   ├── hypr/                       # Hyprland base, user binds, window rules
│   │   ├── dms/
│   │   │   ├── plugins/                # Bar and daemon plugins (weather, clock, network, game overlay)
│   │   │   └── patches/                # Unified diff patches applied to the unpacked Dux shell
│   │   ├── dfiles/                     # Dux Files UI settings (showSystemPartitions, view defaults)
│   │   ├── systemd/user/               # dms drop-in that runs the patch copy at start
│   │   ├── ghostty/                    # Ghostty terminal styling & keybinds
│   │   ├── fish/conf.d/dotfiles.fish   # Shared Fish settings
│   │   ├── pipewire/                   # Mic volume protection (Discord / Chromium fix)
│   │   ├── gtk-3.0/                    # GTK3 styling & colors
│   │   └── gtk-4.0/                    # GTK4 styling & colors
│   ├── .local/bin/
│   │   ├── dms-patch-shell             # Builds DMS_SHELL_DIR from embedded UI + unified patches before start
│   │   └── dms-game-overlay            # Super: Control Center in games, launcher on desktop
│   └── .bashrc                         # Base interactive bash config
│
├── desktop/                            # STOWED ONLY ON DESKTOP
│   └── .config/
│       ├── hypr/
│       │   └── desktop.lua             # Desktop overrides (Zen autostart, secondary screen PiP, Discord ws10)
│       ├── dms/                        # Monochrome theme, bottom main bar + portrait bar
│       └── matugen/                    # Desktop color palette config
│
├── laptop/                             # STOWED ONLY ON LAPTOP
│   └── .config/
│       ├── hypr/
│       │   └── laptop.lua              # Laptop overrides (centered 16:9 PiP)
│       ├── dms/                        # Monochrome theme, one top bar
│       └── matugen/                    # Laptop color palette config
│
├── install.sh                          # Light installer with auto-detection & dry-run mode
├── .stow-local-ignore                  # Prevents docs/installer from linking to $HOME
└── .gitignore                          # Ignores backups, runtime palettes, and secrets
```

---

## Installation & Deployment

### 1. Prerequisites & Installation

1. **Install Dux 2.2.1** (`dms`):
   The shell UI ships inside the `dms` binary. Follow the official installation instructions at **[duxlabs.dev](https://duxlabs.dev/)**. This repo does not contain a copy of the shell.

2. **Install Core System Packages** (Arch Linux / CachyOS):
   ```bash
   sudo pacman -S --needed stow git patch hyprland xdg-desktop-portal-hyprland \
                           xdg-desktop-portal-gtk adw-gtk-theme papirus-icon-theme \
                           wl-clipboard cliphist ghostty fish oo7 localsend
   ```
   Install `dux-files-bin` from the AUR or Dux Labs repo for Dux Files. This setup uses oo7 for Secret Service. On fresh installs, `./install.sh` automatically wires `pam_oo7.so` into `/etc/pam.d/{greetd,login,passwd}` (idempotently, with backup and `dms auth validate` rollback) so password logins auto-unlock the keyring and browsers like Brave do not hang on a locked keyring. Use `--skip-oo7-pam` to opt out.

### 2. Clone the Repository

Clone directly into `~/dotfiles`:

```bash
git clone https://github.com/soulis-1256/dotfiles.git ~/dotfiles
cd ~/dotfiles
```

### 3. Test with Dry-Run (No Changes Made)

Preview the files that need backing up and check both packages together with GNU Stow:

```bash
./install.sh --dry-run
```

Stow simulates the install before any backup. It allows regular files to be backed up and reports conflicting symlinks, directories and duplicate package paths. Use `--no-backup` to treat regular files as conflicts too. Both `--dry-run` and `--dry-run --unstow` leave the home directory unchanged.

### 4. Deploy Dotfiles

The installer automatically detects whether the machine is a **Desktop** or **Laptop** (via hardware chassis and display detection) and deploys `common` plus the appropriate machine profile:

```bash
./install.sh
```

Backups keep their relative paths under a new `~/.config_backup_<timestamp>_<suffix>/` directory. If deployment fails, the installer restores files whose original paths are still free. It leaves occupied paths alone and reports where to find the backup. Unstowing removes links and leaves backups in place.

If an older installer already moved files before Stow aborted, keep that backup. Run the fixed installer again to link the missing paths. No restore is needed to retry.

Hyprland can start before DMS generates its local configuration. For the optional title bars, run `~/.local/bin/hyprbars-rebuild` with the build tools installed, then log out and back in. Use `systemctl --user enable --now hyprbars-rebuild.path` to watch for Hyprland upgrades.

> **Manual Override:** You can explicitly choose a profile:
> * `./install.sh --profile desktop`
> * `./install.sh --profile laptop`

### 5. Set up the login screen and displays

The Dux desktop and the boot login screen are separate. The default install enables the desktop for Hyprland sessions. To use the Dux greeter, install `greetd` and `dux-greeter-bin`, then run these commands as your normal user. The first command also deploys the dotfiles, so it can replace step 4.

```bash
./install.sh --greeter
systemctl is-enabled greetd.service
```

`--greeter` uses `sudo` for greeter setup and automatically syncs your Dux theme, wallpaper and settings. Sync can grant the greeter group access to Dux and Quickshell directories. Your Fish alias stays unchanged. Confirm that greetd is enabled before rebooting.

Run `dms-greeter status` **after the next login**. A session started before you joined the `greeter` group can report missing links and permission denied for the greeter cache. If only the video wallpaper source is missing and you use a static background, you can ignore that warning.

Select **Hyprland** at login. This configuration starts `hyprland-session.target` itself. The greeter can list **Hyprland (uwsm-managed)** even when the optional [UWSM](https://wiki.hypr.land/useful-utilities/uwsm/) executable is missing. In that case the session exits immediately. From a text console, `start-hyprland` starts a session directly.

**Refresh rate, position, rotation, scaling and VRR are local to each machine.** Dux writes them to `~/.config/hypr/dms/outputs.lua`. Git deliberately ignores this file. The desktop profile assigns workspaces to DP-1 and DP-2 but leaves their modes to Dux. On a fresh install the preferred mode can be 60 Hz even on a high-refresh display.

Open Dux display settings, choose the resolution and refresh rate for each output, arrange the displays and apply. Check the active modes inside Hyprland with `hyprctl monitors`. When reinstalling on identical hardware, you can also restore your saved `outputs.lua` before starting Hyprland.

The installer prepares the custom launcher for the next start of `dms.service`. If you installed during a running Hyprland session, save your work and log out and back in. To check for missing widgets in that session, run `dms ipc call plugins list` and `journalctl --user -b -u dms.service`.

### 6. Receive files with LocalSend

The Hyprland rules control window placement only. [LocalSend](https://github.com/localsend/localsend#setup) uses port 53317 for UDP discovery and TCP transfers by default. If UFW blocks a phone on your trusted LAN, use its Wi-Fi IPv4 address and the PC's receiving interface in place of the examples below.

```bash
ip -4 route get 192.168.1.50
/usr/bin/sudo ufw allow in on enp3s0 from 192.168.1.50 to any port 53317 comment LocalSend
```

Use the interface after `dev` in the first command. Keep LocalSend open on both devices and retry the transfer. If the phone's address changes, remove the old rule with `/usr/bin/sudo ufw delete allow in on enp3s0 from 192.168.1.50 to any port 53317` and add the new one. The installer leaves firewall changes to the machine owner.

---

## Management & Workflow

Run `./tests/install.sh` to exercise all three profiles, conflict handling and rollback with real Stow in temporary home directories. The tests stub out user services and desktop reloads.

On CachyOS, run `./tests/dms.sh` after a Dux upgrade. It checks every patch against the installed shell, compiles the changed QML and plugins with Qt, and loads components that work offscreen in Quickshell.

Edits to Stow-managed symlinks appear in `~/dotfiles/`. Local files such as `~/.config/fish/config.fish` stay outside the repository.

- **Check status & changes:**
  ```bash
  cd ~/dotfiles
  git status
  git diff
  ```
- **Commit and push updates:**
  ```bash
  git add .
  git commit -m "Update configuration"
  git push
  ```
- **Unstow / Remove symlinks cleanly:**
  ```bash
  ./install.sh --unstow
  ```

---

## Secrets & Local Overrides

Private API keys, tokens, or machine-specific configurations should remain uncommitted.
- Fish loads shared settings from `~/.config/fish/conf.d/dotfiles.fish` and then reads the local `~/.config/fish/config.fish`. Keep machine-specific changes and installer additions in the local file. The shared settings also source `~/.config/fish/secrets.fish` when present.
- When upgrading from the old layout, rerun `./install.sh`. It replaces the old dangling `config.fish` link with the system default from `/etc/skel` if available. Existing local files stay untouched.

---

## Tiling and floating windows

Hyprland dwindle is the tiling layout. `general.layout` is `dwindle` in `hyprland.lua`.

`SUPER+F` toggles the focused window between floating and tiled. `SUPER+right-click` is Hyprland's resize. Double-click on a hyprbar toggles maximize. There is no mosaic layout, no drag-to-edge snap, and no float-everything mode.

The workspace switcher shows an app hover preview when that workspace has at least one native floating window.

---

## What stays custom

Dux owns the shell. These dotfiles add the pieces around it.

- **Plugins** live in `common/.config/dms/plugins/`. Only `common` supplies the plugins and patches. Both machine profiles use them.
- **Unified patch files** live in `common/.config/dms/patches/`. Before `dms.service` starts, `dms-patch-shell` caches the embedded UI and applies the patches to a clean copy. The patches target Dux 2.2.1. The service loads the result from `DMS_SHELL_DIR`. Check `journalctl --user -u dms.service -b` for warnings about skipped patches after upgrades.
- **Dux Files file chooser.** `common/.config/xdg-desktop-portal/hyprland-portals.conf` prefers `dfiles` for `org.freedesktop.impl.portal.FileChooser`, with Hyprland and GTK behind it. The portal description and system services are provided system-wide by `dux-files-bin`.
- **Desktop lights, off unless you ask.** `tools/openrgb-theme/` is this PC's OpenRGB hook for scheme changes. Stow ignores `tools/`, and `install.sh` does not link it. `tools/openrgb-theme/enable.sh` turns it on here. The README in that directory has the wiring and the undo command.
