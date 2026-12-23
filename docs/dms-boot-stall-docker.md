# Dux startup stall on fast logins with Docker enabled

[Installation](../README.md) · [Maintenance](maintenance.md) · [Troubleshooting](troubleshooting.md)

When `docker.service` is enabled at boot, signing in quickly through `greetd` can leave Hyprland on a blank grey screen for 7 to 14 seconds before Dux loads its bars, wallpaper and tray. Waiting at the login screen for 15 seconds avoids the pause.

## Why it happens

On Arch and CachyOS, a few systemd unit dependencies line up behind DHCP:

1. `docker.service` is wanted by `multi-user.target` and pulls in `network-online.target`, which runs `NetworkManager-wait-online.service` until DHCP finishes.
2. `greetd.service` does not wait for `multi-user.target`, so you can sign in and start Hyprland while the network wait is still running.
3. `power-profiles-daemon.service` orders itself after `multi-user.target` and `display-manager.target`. Even when requested over D-Bus (`org.freedesktop.UPower.PowerProfiles`), systemd holds it queued until `multi-user.target` is reached.
4. During startup, Dux queries `power-profiles-daemon` synchronously before finishing initialization. As soon as DHCP finishes and `multi-user.target` clears, `power-profiles-daemon` starts and Dux appears immediately.

Any other enabled system service that combines `WantedBy=multi-user.target` with `Wants=network-online.target` causes the same delay.

## Check whether this affects you

Look for `NetworkManager-wait-online.service` holding up `multi-user.target`:

```bash
systemd-analyze critical-chain
```

You can also compare the boot timestamps directly:

```bash
journalctl -b -u NetworkManager-wait-online.service -u docker.service -u power-profiles-daemon.service --no-pager
journalctl --user -b -u dms.service --no-pager | grep -E "Saving logs|Configuration Loaded|Started Dux"
```

## Switch Docker to socket activation

Disable eager boot startup and let systemd start `dockerd` on demand through its socket instead:

```bash
sudo systemctl disable docker.service
sudo systemctl enable --now docker.socket
```

Confirm the unit states (`disabled` and `enabled`):

```bash
systemctl is-enabled docker.service docker.socket
```

With only `docker.socket` enabled, `multi-user.target` no longer waits on DHCP, `power-profiles-daemon.service` starts right away and Dux loads in about a second even on fast logins.

Keep two tradeoffs in mind:

- Containers with `--restart always` or `unless-stopped` do not start at boot until something first connects to `/var/run/docker.sock` (for example, `docker ps`).
- The first `docker` command after a reboot takes roughly half a second longer while `dockerd` starts.

## Alternatives for always-on boot containers

If you need `docker.service` enabled so containers start automatically at boot, pick one of these instead:

1. Drop the `multi-user.target` ordering from `power-profiles-daemon.service` using `sudo systemctl edit power-profiles-daemon.service`, since it does not depend on networking or Docker:

   ```ini
   [Unit]
   After=
   After=display-manager.target
   ```

2. Or disable `NetworkManager-wait-online.service` (`sudo systemctl disable NetworkManager-wait-online.service`) if you do not mind boot containers starting a few seconds before your network interface gets its DHCP lease.
