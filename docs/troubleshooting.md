# Troubleshooting

[Installation](../README.md) · [Maintenance](maintenance.md)

## Login returns to the greeter

Select **Hyprland** at login. To test the session independently of the greeter, sign in on a free text console and run `start-hyprland`.

After enabling the greeter, sign out and back in before checking `dms-greeter status`. The previous session can lack the new group membership and report permission errors. A missing video wallpaper is harmless when you use a static background.

## Missing launcher or widgets

If you ran the installer inside Hyprland, save your work and log out and back in to load the prepared shell. In the new session, check the plugin list and look for skipped patches or startup errors.

```bash
dms ipc call plugins list
journalctl --user -b -u dms.service
```

If **Super** alone does nothing, check the [personal paths](maintenance.md#personal-paths-and-applications). For window rules, inspect the class and title with `hyprctl clients | grep -E '(class|title)'`. To inspect keyboard events, install `wev` with `sudo pacman -S --needed wev` and run `wev`.

## Dux Files cannot show drives or network locations

[Dux Files](https://github.com/duxlabs-dev/dux-files) uses `udisks2` for drives and `gvfs` for network locations. The file manager treats both as optional. The desktop package command installs `gvfs`, which also pulls in `udisks2` on Arch and CachyOS.

On an existing installation, finish any file transfers before restarting Dux Files. Run these commands in your desktop session.

```bash
sudo pacman -S --needed gvfs udisks2
dfiles restart
dfiles devices list
```

If the sidebar still reports a missing service, sign out and back in. For Windows or Samba shares, also install `gvfs-smb`. For NFS shares, install `gvfs-nfs`.

## Repeated keyring prompts

The installer enables the oo7 user service when available and adds missing `pam_oo7.so` entries to existing login files unless you pass `--skip-oo7-pam`. It backs up the files it changes and rolls them back if Dux validation of an updated login service fails.

Check the login service you use. For console login, run `dms auth validate --service login`. For the Dux greeter, run `dms auth validate --service greetd`. These checks cover the PAM configuration. To check the running Secret Service provider and the available collections, sign in with your password and run the following in that session.

```bash
busctl --user status org.freedesktop.secrets
oo7-cli list-collections
```

Check that oo7 owns the service. A fingerprint-only or automatic login can leave the keyring locked because oo7 needs the login password to unlock it. See [oo7's PAM integration](https://github.com/linux-credentials/oo7/tree/main/pam) before changing system login files manually.

## Missing title bars

The [hyprbars fork](../common/.config/hypr/plugins/hyprbars/) needs a build matching the installed Hyprland headers. The installer attempts the initial build and enables the [rebuild watcher](../common/.config/systemd/user/hyprbars-rebuild.path) when available. If a Hyprland update leaves the bars missing, check the watcher and run the rebuild manually.

```bash
systemctl --user status hyprbars-rebuild.path
~/.local/bin/hyprbars-rebuild
```

**Save your work, then log out and back in to load the new build.** Unloading the plugin in a live session can crash Hyprland because existing window decorations still reference the old library.

## Window placement and Steam notifications

Hyprland uses the dwindle layout. **Super + F** toggles floating, **Super + right-drag** resizes a window and double-clicking its title bar toggles maximize. The workspace switcher shows a hover preview when the workspace has a native floating window.

Steam's XWayland notifications can overlap the bar. [steam-toasts.lua](../common/.config/hypr/dms/steam-toasts.lua) moves them inside each monitor's usable area. On a right-edge bar, a toast may still jump briefly if Steam moves it back to the screen edge.

## LocalSend cannot find a device

Install the optional app with `paru -S --needed localsend`. Open it on both devices. [LocalSend](https://github.com/localsend/localsend#setup) uses port 53317 for UDP discovery and TCP transfers by default. Hyprland rules only affect window placement.

If UFW blocks a phone on a trusted LAN, use the phone's actual IPv4 address and the interface shown after `dev`. The example uses `192.168.1.50` and `enp3s0`.

```bash
ip -4 route get 192.168.1.50
/usr/bin/sudo ufw allow in on enp3s0 from 192.168.1.50 to any port 53317 comment LocalSend
```

To remove the exception, repeat the rule with `delete` before `allow`. Remove the old rule if the phone's address changes. The installer leaves the firewall unchanged.
