# soulis-1256 / dotfiles

[Hyprland](https://hypr.land/) and [Dux](https://duxlabs.dev/) dotfiles for Arch Linux and CachyOS.

## 1. Start from a text console

Choose **No Desktop** on CachyOS or start with a minimal Arch Linux installation.

Boot into the installed system with networking, `sudo` and your graphics driver ready. Sign in as your regular user and run steps 2–5 in Bash at the text console.

## 2. Install the recommended packages

When pacman prompts for a Vulkan driver, choose the one for your GPU.

```bash
sudo pacman -Syu --needed \
    base-devel git stow less jq python \
    hyprland greetd xdg-desktop-portal-hyprland xdg-desktop-portal-gtk \
    xdg-user-dirs xdg-utils gvfs \
    dux-shell dux-gop matugen ghostty fish zed oo7 \
    loupe libheif vlc vlc-plugin-ffmpeg vlc-plugin-freetype \
    pipewire-alsa pipewire-pulse wireplumber \
    wl-clipboard cliphist wtype libnotify \
    adw-gtk-theme papirus-icon-theme noto-fonts noto-fonts-emoji
```

## 3. Install Dux Files and the login screen

Run your distribution's block, then the shared command.

**CachyOS**

```bash
sudo pacman -S --needed paru dux-qt-runtime
```

**Arch Linux**

```bash
mkdir -p ~/builds
git clone https://aur.archlinux.org/paru.git ~/builds/paru
cd ~/builds/paru
less PKGBUILD
makepkg -si
paru -S --needed dux-qt-runtime-bin
```

**Both distributions** — review the AUR build files when prompted.

```bash
paru -S --needed dux-files-bin dux-greeter-bin
```

## 4. Clone and preview

```bash
git clone https://github.com/soulis-1256/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh --greeter --dry-run
```

Check the detected profile, the files marked for backup and the [personal paths and browser settings](docs/maintenance.md#personal-paths-and-applications).

## 5. Deploy and reboot

Run as your regular user. The installer requests `sudo` for the login screen and keyring.

```bash
./install.sh --greeter
systemctl is-enabled greetd.service
```

Once the last command prints `enabled`, reboot. At the Dux login screen, select **Hyprland** and sign in.

## 6. First login

Press **Super + grave** (the backtick key) to open Ghostty.

```bash
systemctl --user is-active dms.service
hyprctl monitors
```

Check for `active` and a list of your displays.

- **Super + comma** opens Dux Settings. Set your display layout, scaling and refresh rates.
- **Super + E** opens Dux Files.

## Gaming

On Arch Linux, enable `[multilib]` in `/etc/pacman.conf` by uncommenting the section and its `Include` line.

Install Steam and Epic Games Launcher on either distribution.

```bash
paru -Syu --needed steam epic-games-launcher-bin
```

When prompted, choose the 32-bit Vulkan driver for your GPU.

## Reference

- [Maintenance and themes](docs/maintenance.md)
- [Hide generated color changes from Git with `skip-worktree`](docs/maintenance.md#frequently-changing-themes)
- [Troubleshooting](docs/troubleshooting.md)
