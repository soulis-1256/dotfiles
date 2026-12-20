# Sync OpenRGB with Dux and Matugen

This optional desktop hook sets the fans, cooler, keyboard and GPU to the primary color of the current Dux theme. It leaves RAM lighting alone. See the [hardware and LED layout](../tools/openrgb-theme/README.md) before using it on a different PC.

## Install OpenRGB

After installing the desktop profile, run these commands from your Dux session.

```sh
sudo pacman -S --needed openrgb
sudo modprobe i2c-dev
openrgb --noautoconnect --list-devices
```

Check for the B650 AORUS ELITE AX V2, Razer BlackWidow V3 TKL and Gigabyte Radeon RX 9060 XT. The GPU uses `i2c-dev`. The OpenRGB 1.1 package loads it automatically on future boots. Leave `openrgb.service` disabled.

## Connect Matugen to OpenRGB

The [hook configuration](../tools/openrgb-theme/openrgb.toml) assumes your home directory is `/home/soulis`. If yours differs, update `input_path` first.

```sh
cd ~/dotfiles
./tools/openrgb-theme/enable.sh
```

The script links both commands into `~/.local/bin` and creates the Matugen links inside the repo. The installer uses Stow with `--no-folding`, so files added afterward need links in your home directory too. Skip any link that already points to the correct file.

```sh
mkdir -p ~/.config/matugen/dms/configs ~/.config/matugen/templates
ln -s ~/dotfiles/tools/openrgb-theme/openrgb.toml ~/.config/matugen/dms/configs/openrgb.toml
ln -s ~/dotfiles/tools/openrgb-theme/openrgb.hex ~/.config/matugen/templates/openrgb.hex
```

## Run the first sync

Run `openrgb-toggle on`, then switch to a different Dux color scheme and back. The first run may say **no cached scheme** until Matugen generates the colors. Running `openrgb-toggle` without an argument again would pause sync.

If you're using dark mode, you can trigger the same refresh from the terminal by briefly switching to light mode.

```sh
openrgb-toggle on
dms ipc call theme light
sleep 5
dms ipc call theme dark
```

Wait a few seconds for device detection, then check the result.

```sh
openrgb-toggle status
tail -5 ~/.cache/openrgb-theme.log
```

For the red theme in dark mode, expect `status: on (cached scheme: #f44336)` and a log entry ending in `set f44336 -> e70e09`. The second value is the gamma-corrected color sent to the LEDs.

## Everyday controls

| Command | Effect |
| --- | --- |
| `openrgb-toggle` | Toggle lighting and theme sync |
| `openrgb-toggle off` | Turn off the lights and pause sync |
| `openrgb-toggle on` | Resume sync and apply the latest cached color |
| `openrgb-toggle status` | Show sync state and cached color |

## Troubleshooting

- **No cached scheme after switching themes** — Check that `dms ipc call settings get runUserMatugenTemplates` prints `true`. In Dux Settings, enable **Matugen templates → Run user templates**. Verify both Matugen links above, then switch schemes again.
- **The log says `paused`** — Run `openrgb-toggle on`. Matugen keeps updating `~/.cache/openrgb-theme.hex` while the lights are off.
- **The log says `gpu skipped`** — Run `sudo modprobe i2c-dev` and repeat the device check. If devices are missing after a fresh package install, reboot to apply the packaged device permissions.

## Remove the hook

Remove the two extra links you created in your home directory, then run the cleanup script for the repo and command links.

```sh
test -L ~/.config/matugen/dms/configs/openrgb.toml && unlink ~/.config/matugen/dms/configs/openrgb.toml
test -L ~/.config/matugen/templates/openrgb.hex && unlink ~/.config/matugen/templates/openrgb.hex
~/dotfiles/tools/openrgb-theme/disable.sh
```
