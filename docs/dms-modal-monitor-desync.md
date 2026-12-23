# Dux modals off-center or clipped on a second monitor

[Installation](../README.md) · [Maintenance](maintenance.md) · [Troubleshooting](troubleshooting.md)

On multi-monitor setups where displays have different sizes or orientations, reusable Dux modals such as the clipboard menu (`Super + V`) or launcher can appear off-center or mostly clipped off the edge the first time you open them on another monitor.

For example, with a `650x550` clipboard modal on a `1080`-wide portrait display next to a `2560`-wide primary display, the modal should land at `x = 215` (centered). When the bug hits, Dux computes `x = 955` using the primary monitor's width instead, leaving only the leftmost `125 px` visible. Closing and reopening the modal on the same monitor centers it immediately, which makes the bug look random.

## Why it happens

Four behaviors interact on `dux-shell 2.2.1`, `dux-qt-runtime 0.4.88`, `Qt 6.12` and `Hyprland 0.57.2`:

1. With `//@ pragma RenderControl` enabled in Dux's `shell.qml`, `dux-qt-runtime` keeps a hidden modal's `QQuickWindow` and underlying `wl_surface` alive for reuse rather than destroying them on close, even when the next open targets a different display.
2. In Hyprland `0.57.2`, mapping a layer surface adds that monitor to the surface's `m_enteredOutputs` and sends `wl_surface.enter`. Unmapping, destroying the layer role or remapping the reused surface on another monitor does not send `wl_surface.leave` for the old monitor.
3. When the modal opens on monitor B after previously opening on monitor A, Dux assigns `contentWindow.screen = B` and Hyprland configures the layer surface at monitor B's size, then sends `wl_surface.enter(B)`. Because `wl_surface.leave(A)` was never sent, Qt sees both `[A, B]` in `QWaylandSurface::m_screens`, picks the oldest entered screen (`A`) and flips `contentWindow.screen` back to A.
4. `Modals/Common/DModalHost.qml` and `Modals/DLauncherV2/DLauncherV2ModalHost.qml` derived `effectiveScreen` and the centering dimensions from `contentWindow.screen` rather than the actual configured surface size, so the modal jumped to monitor A's coordinates on monitor B's surface.

## Why it only happens once per monitor

The mismatch triggers once per `dms` process lifetime (or after a monitor disconnects and reconnects):

1. First open on monitor A: Hyprland records `[A]` and sends `wl_surface.enter(A)`.
2. First open on monitor B: Hyprland adds B (`[A, B]`) and sends `wl_surface.enter(B)`. Qt selects the oldest entered screen (`A`) and misplaces the modal.
3. Subsequent opens on monitor B: B is already in `m_enteredOutputs`, so Hyprland skips sending `wl_surface.enter(B)` and `contentWindow.screen` stays on B.

Opening on monitor B first after boot and then switching to monitor A triggers the same issue in reverse once on monitor A.

## Local workaround

[11-modal-screen-sync.patch](../common/.config/dms/patches/11-modal-screen-sync.patch) works around the desync without hardcoding any monitor names or resolutions. [dms-patch-shell](../common/.local/bin/dms-patch-shell) applies it automatically before `dms.service` starts:

- Both modal hosts track `_assignedScreen` when opening so `effectiveScreen` keeps the requested target instead of letting Qt's stale `contentWindow.screen` override it.
- Centering uses the compositor-configured `contentWindow.width` and `contentWindow.height` once `frameGate.ready` is true, matching the real layer surface dimensions without pre-configure flicker.
- `onQuickshellScreensChanged` updates or clears `_assignedScreen` if that monitor disappears on hotplug or DPMS.

## Checking after package updates

To check whether the underlying bug is still present without touching your active session, run a minimal `//@ pragma RenderControl` `PanelWindow` via `dms qs` under `WAYLAND_DEBUG=1` that opens on monitor A, hides, switches `screen` to monitor B and opens again. If `zwlr_layer_surface_v1.destroy()` is not accompanied by `wl_surface.leave(A)` or `wl_surface.destroy()`, and `PanelWindow.screen` flips back to A on `wl_surface.enter(B)` while `width` and `height` stay at B's size, the bug is still active.

To verify patch compatibility from `~/dotfiles`:

```bash
env -u QT_QPA_PLATFORMTHEME -u QT_QPA_PLATFORMTHEME_QT6 ./tests/dms.sh
```

## When the patch can be removed

You can drop `11-modal-screen-sync.patch` once any one of these lands upstream:

- `dux-shell` stops relying solely on `contentWindow.screen` for `effectiveScreen` and modal centering in `DModalHost.qml` and `DLauncherV2ModalHost.qml`.
- `dux-qt-runtime` recreates the backing `wl_surface` when `WlrLayershell::setScreen()` moves a `RenderControl` window to a different output.
- Hyprland emits `wl_surface.leave` for the old output when a reused layer surface unmaps or remaps on a new monitor.
