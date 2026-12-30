# Maintaining the desktop

[Installation](../README.md) · [Troubleshooting](troubleshooting.md)

## Profiles and backups

Run commands from `~/dotfiles`. [The installer](../install.sh) deploys `common/` plus the detected machine profile with GNU Stow. It keeps directories such as `~/.config/hypr` real and links the managed files inside them.

| Package | Contents |
| --- | --- |
| [common](../common/) | Hyprland Lua, Dux plugins and patches, Dux Files preferences, Ghostty, Fish, PipeWire, GTK and user services |
| [desktop](../desktop/) | Red Dux theme, bottom and portrait bars, Matugen templates, workspace assignments for `DP-1` and `DP-2` and Zen autostart |
| [laptop](../laptop/) | Monochrome Dux theme, top bar and laptop window rules |

To override detection, add `--profile desktop` or `--profile laptop` to both the preview and deployment commands. Use `--profile common` to deploy only the shared package. To switch profiles, unstow the old one before deploying the new one. For example, to switch from desktop to laptop, run the following from the repository root.

```bash
./install.sh --profile desktop --unstow --dry-run
./install.sh --profile desktop --unstow
./install.sh --profile laptop --dry-run
./install.sh --profile laptop
```

By default, conflicting regular files move to `~/.config_backup_<timestamp>_<suffix>/` with their relative paths preserved. `--no-backup` treats them as conflicts. Unrelated symlinks or conflicting directories can stop the preview. If deployment fails, the installer restores backups where the original path is still free. Inspect the remaining backups before restoring anything manually.

`./install.sh --unstow` removes the selected Stow links. It leaves backups, local files, installed packages, services and system configuration in place.

## Login and display settings

The installer configures Dux directly. Skip the interactive Dux installer and `dms setup`. The `--greeter` flag syncs your Dux settings, theme and wallpaper to the login screen. This can give the greeter group access to Dux and Quickshell directories. Check `dms-greeter status` after signing in through the greeter.

To start Hyprland from a text console on a fresh install, omit `greetd` and `dux-greeter-bin` from the package commands and drop `--greeter` from both installer commands. Sign out and back in after deployment. Run `start-hyprland` each time you want to start the desktop.

Dux saves display settings in `~/.config/hypr/dms/outputs.lua`, outside Git. Check the applied settings with `hyprctl monitors`.

## Personal paths and applications

- The [default apps script](../tools/default-apps.sh) sets Loupe for images, VLC for video and Zed for text and code. It skips missing apps and preserves existing defaults in `~/.config/mimeapps.list`. Change them in **Dux Settings → Default Apps**. After installing an app later, run `./tools/default-apps.sh` to fill in missing defaults.
- The Super key binding in [binds-user.lua](../common/.config/hypr/dms/binds-user.lua) points to `/home/soulis/.local/bin/dms-game-overlay`. Adjust that path and the [GTK bookmarks](../common/.config/gtk-3.0/bookmarks) for a different home directory. The [desktop settings](../desktop/.config/dms/settings.json) also contain a personal path for the optional Crimson Voltage theme.
- The [desktop profile](../desktop/.config/hypr/desktop.lua) launches `zen-browser` on workspace 1. Install it with `paru -S --needed zen-browser-bin` or change the launch command and `BROWSER` in [hyprland.lua](../common/.config/hypr/hyprland.lua) and [.profile](../common/.profile). The optional Discord and Spotify shortcuts require those apps separately.
- Fish reads [shared settings](../common/.config/fish/conf.d/dotfiles.fish) before `~/.config/fish/config.fish`. Keep local additions there. The shared file also sources `~/.config/fish/secrets.fish` when present. To use Fish as your login shell, run `chsh -s /usr/bin/fish` and sign in again.
- On upgrade, `./install.sh` replaces the old dangling Fish configuration link with the system default from `/etc/skel` when available. It preserves existing local files.
- On vanilla Arch, use `sudo pacman -Syu` for system updates. The `update` alias in [.bashrc](../common/.bashrc) assumes CachyOS. Override it locally in `~/.bashrc.local` if needed.
- The [OpenRGB integration](../tools/openrgb-theme/README.md) is optional. Its own setup script enables it on supported hardware.

## Audio and media

- `pipewire-pulse` installs PipeWire and exposes the [PulseAudio protocol](https://docs.pipewire.org/page_module_protocol_pulse.html) to clients such as `pactl`. The [audio startup check](../common/.local/bin/audio-reprobe) uses it to detect missing outputs. The [microphone rule](../common/.config/pipewire/pipewire-pulse.conf.d/10-block-source-volume.conf) prevents matching Discord and Chromium clients from changing the global input volume. WirePlumber manages device routing and `pipewire-alsa` connects ALSA applications.
- Loupe uses `libheif` to open HEIC, HEIF and AVIF images. Dux Files also offers image previews.
- The `vlc` package installs the player. `vlc-plugin-ffmpeg` adds codec support and `vlc-plugin-freetype` renders subtitles and on-screen text. For the full set of plugins, install `vlc-plugins-all` alongside `vlc`.

## Epic Games Launcher and umu

The native Linux Epic Games Launcher (`0.139.0`) launches its pinned GE-Proton build directly against host libraries instead of inside Valve's Steam Linux Runtime (`pressure-vessel`) container ([GloriousEggroll/proton-ge-custom#1100](https://github.com/GloriousEggroll/proton-ge-custom/issues/1100)). Running GE-Proton bare against rolling host libraries such as Arch/CachyOS `glibc` is unsupported and can trigger native `ntdll.so` `segv_handler` / `save_context` crashes with Easy Anti-Cheat.

Using [egl-umu](https://github.com/Open-Wine-Components/egl-umu) wraps Epic Games Launcher's Proton invocation through [umu-launcher](https://github.com/Open-Wine-Components/umu-launcher) so games run inside the Steam Linux Runtime container while keeping existing installs and prefixes (`~/.local/share/com.epicgames.eglv2/compat/compatdata/`).

Close Epic Games Launcher before installing. Pin a GE-Proton release (rather than the default `UMU-Proton`) so `PROTON_WAYLAND_MONITOR=DP-1` in [epic-games-launcher.desktop](../desktop/.local/share/applications/epic-games-launcher.desktop) continues to work — verified on this desktop with `GE-Proton11-20` and `umu-launcher` 1.4.4.

```bash
mkdir -p ~/.config
printf 'EGL_PROTON_PIN=GE-Proton11-20\n' > ~/.config/egl-umu.conf

curl -fsSL https://raw.githubusercontent.com/Open-Wine-Components/egl-umu/main/egl-umu -o /tmp/egl-umu
chmod +x /tmp/egl-umu
/tmp/egl-umu --umu-install
rm -f /tmp/egl-umu
```

`--umu-install` overwrites `~/.local/share/applications/epic-games-launcher.desktop` through the Stow symlink and drops the Wayland environment variables. Restore the managed desktop entry and verify the installation.

```bash
git -C ~/dotfiles checkout -- desktop/.local/share/applications/epic-games-launcher.desktop
update-desktop-database ~/.local/share/applications
egl-umu --umu-status
```

Launch Epic Games Launcher from the app menu and start a game once. On first launch, `umu` downloads the Steam Linux Runtime container and runs one-time `ProtonFixes`. Confirm it ran through `umu` in `~/.cache/com.epicgames.eglv2/umu-shim.log`.

**Subject to review:** A future Epic Games Launcher release may run Proton inside a proper runtime container natively (or adopt `umu` directly), making this workaround unnecessary. Periodically recheck upstream launcher updates; once fixed, revert with:

```bash
egl-umu --umu-uninstall
rm -f ~/.config/egl-umu.conf
```

Then change `egl-umu` back to `EpicGamesLauncher` in [epic-games-launcher.desktop](../desktop/.local/share/applications/epic-games-launcher.desktop).

## Fortnite FPS limit

For the 180 Hz display, set both gameplay and lobby limits to 178 FPS. Launch Fortnite once through Epic Games Launcher, then close the game and run the following command.

```bash
sed -i -e 's/^FrameRateLimit=[0-9.]*/FrameRateLimit=178.000000/' \
    -e 's/^FrontendFrameRateLimit=[0-9]*/FrontendFrameRateLimit=178/' \
    "$HOME/.local/share/com.epicgames.eglv2/compat/compatdata/Fortnite/pfx/drive_c/users/steamuser/AppData/Local/FortniteGame/Saved/Config/WindowsClient/GameUserSettings.ini"
```

## After an upgrade

This configuration targets Hyprland 0.57 and Dux 2.2.1. Before `dms.service` starts, [dms-patch-shell](../common/.local/bin/dms-patch-shell) extracts the UI from the stock `dms` binary, applies [the shared patches](../common/.config/dms/patches/) to a cached copy and prepares `DMS_SHELL_DIR`. Both profiles use the same [plugins](../common/.config/dms/plugins/).

Run these checks from the repository root. The installer tests use temporary homes and stub desktop services. The Dux test needs the installed shell, `quickshell` and Qt's `qmlcachegen` from `qt6-declarative`. It checks generated Lua includes, patch compatibility and offscreen QML loading. Clear the session's GTK theme overrides for this test so Qt can run without a display.

```bash
./tests/install.sh
env -u QT_QPA_PLATFORMTHEME -u QT_QPA_PLATFORMTHEME_QT6 ./tests/dms.sh
```

If a patch fails, inspect the [Dux service log](troubleshooting.md#missing-launcher-or-widgets) before restarting the session. For title bars, see [rebuilding hyprbars](troubleshooting.md#missing-title-bars).

## Reviewing configuration changes

Editing a Stow-managed file also changes its target in Git. Review the diff before staging. For example, to save only the desktop preferences, run the following.

```bash
cd ~/dotfiles
git status --short
git diff
git add -- desktop/.config/dms/settings.json
git diff --cached
git commit -m "Update desktop preferences"
```

### Frequently changing themes

Dux regenerates application colors when you switch themes. Git tracks these files so fresh installs start with the committed palette.

If you experiment with themes often, you can hide changes to the four generated files below from `git status`. Run this from the repository root. For the laptop profile, replace `desktop/` with `laptop/` in the last line.

```bash
git update-index --skip-worktree \
    common/.config/ghostty/themes/dankcolors \
    common/.config/gtk-3.0/dank-colors.css \
    common/.config/gtk-4.0/dank-colors.css \
    desktop/.config/dms/zen.css
```

This setting applies only to this clone. Git still reports changes to Dux's `settings.json`. To review or commit a new palette, or before pulling updates to these files, rerun the command with `--no-skip-worktree` and check `git diff`.
