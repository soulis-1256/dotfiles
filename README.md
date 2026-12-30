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

## LocalSend

```bash
paru -S --needed localsend
```

If you use UFW, [LocalSend](https://github.com/localsend/localsend#setup) needs inbound UDP for discovery and TCP for transfers on port 53317. Find your trusted LAN's IPv4 subnet and interface with `ip -4 route show scope link`.

For example, if the route starts with `192.168.1.0/24 dev enp3s0`, run the following command. Substitute your own subnet and interface.

```bash
sudo ufw allow in on enp3s0 from 192.168.1.0/24 to any port 53317 comment LocalSend
```

This allows every device on that subnet to reach LocalSend through that interface, even when DHCP changes a device's address. Only use it on a trusted network.

## Tailscale

Install Tailscale, enable the service at boot and follow the sign-in link from `tailscale up`.

```bash
sudo pacman -S --needed tailscale
sudo systemctl enable --now tailscaled.service
sudo tailscale up
tailscale status
```

Tailscale usually works with the default firewall. If peers use a relay, allowing [UDP 41641](https://tailscale.com/docs/reference/faq/firewall-ports) can help establish a direct connection.

```bash
sudo ufw allow 41641/udp comment 'Tailscale direct connections'
```

Only if you want UFW to allow **all inbound services** over the tailnet, run `sudo ufw allow in on tailscale0`. Tailscale also [manages its own firewall rules](https://tailscale.com/docs/reference/netfilter-modes). Check tailnet access policies before granting broad access.

## Gaming

On Arch Linux, enable `[multilib]` in `/etc/pacman.conf` by uncommenting the section and its `Include` line.

Install Steam and Epic Games Launcher on either distribution.

```bash
paru -Syu --needed steam epic-games-launcher-bin
```

When prompted, choose the 32-bit Vulkan driver for your GPU.

Epic Games Launcher currently launches its pinned GE-Proton bare against host libraries outside the Steam Linux Runtime container ([GloriousEggroll/proton-ge-custom#1100](https://github.com/GloriousEggroll/proton-ge-custom/issues/1100)). On rolling distributions this is unsupported and can cause native `ntdll.so` crashes (including with Easy Anti-Cheat in Fortnite). Routing the launcher through [egl-umu](https://github.com/Open-Wine-Components/egl-umu) is recommended — see [Epic Games Launcher and umu](docs/maintenance.md#epic-games-launcher-and-umu). *Subject to review: a future Epic Games Launcher update may handle runtime containerization natively.*

## Reference

- [Maintenance and themes](docs/maintenance.md)
- [Back up and restore the oo7 keyring](docs/keyring.md)
- [Sync OpenRGB with Dux and Matugen](docs/openrgb.md)
- [Hide generated color changes from Git with `skip-worktree`](docs/maintenance.md#frequently-changing-themes)
- [Troubleshooting](docs/troubleshooting.md)
