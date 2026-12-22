# DMS Modal Off-Center / Clipped on Secondary Monitor

[Installation](../README.md) · [Maintenance](maintenance.md) · [Troubleshooting](troubleshooting.md)

Notes on the multi-monitor modal positioning bug (most visibly affecting the `Super + V` clipboard menu on a portrait/narrower secondary display), why it happens, how it is mitigated locally, and what upstream changes would make the local patch unnecessary.

## Symptom

Opening a reusable DMS modal (such as the clipboard menu via `Super + V` or the launcher/spotlight) on a secondary monitor with different dimensions from the primary monitor occasionally renders it far off-center or mostly clipped off the edge.

On a `2560x1440` primary + `1080x1920` (portrait) secondary setup with the default `650x550` clipboard modal:

- Expected X on the `1080`-wide display: `(1080 - 650) / 2 = 215` (centered).
- Buggy X computed from the `2560`-wide display: `(2560 - 650) / 2 = 955`.
- Visible width on the `1080`-wide display: `1080 - 955 = 125 px` (~19% of the modal on the right edge, with the rest clipped).

Closing the modal and reopening it on the same monitor immediately centers it again, making the bug hard to reproduce on demand.

## Root Cause

The bug comes from a chain across four components when running DMS (`dux-shell 2.2.1`) on `dux-qt-runtime 0.4.88`, `Qt 6.12`, and `Hyprland 0.57.2`:

1. **Layer window reuse in `dux-qt-runtime` (`0ac9ea59`, 2026-12-15)**  
   Under `//@ pragma RenderControl` (enabled in DMS's `shell.qml`), `WlrLayershell::deleteOnInvisible()` returns `false`. Closing a modal destroys its `zwlr_layer_surface_v1` role but keeps the underlying `QQuickWindow` / `QWaylandWindow` and its `wl_surface` alive for reuse — even when the next open targets a different output.
2. **Stale entered output on reused `wl_surface` in Hyprland**  
   In Hyprland `v0.57.2`, `CLayerSurface::onMap()` calls `CWLSurfaceResource::enter(monitor)`, adding the monitor to `m_enteredOutputs` and sending `wl_surface.enter`. Neither `CLayerSurface::onUnmap()` / `onDestroy()` nor a subsequent `CLayerSurface::onMap()` on a different monitor emits `wl_surface.leave` for the old output.  
   *(Note: Wayland allows omitting `leave` purely on hide, so the real compositor-side issue is specifically when the reused `wl_surface` is later mapped as a layer surface on a different monitor while the old monitor remains in `m_enteredOutputs`.)*
3. **Qt 6 picks the oldest entered screen**  
   When the modal opens on Monitor B after previously opening on Monitor A, DMS sets `contentWindow.screen = B`, and Hyprland maps and configures the layer surface at Monitor B's size, then sends `wl_surface.enter(B)`. Because `wl_surface.leave(A)` was never received, Qt's `QWaylandSurface::m_screens` becomes `[A, B]`. `QWaylandWindow::handleScreensChanged()` calls `mSurface->oldestEnteredScreen()`, returning **`A`**, and overwrites `QWindow::screen()` (`contentWindow.screen`) back to Monitor A.
4. **DMS centers from `contentWindow.screen` rather than the mapped surface size**  
   Both `Modals/Common/DModalHost.qml` and `Modals/DLauncherV2/DLauncherV2ModalHost.qml` derived `effectiveScreen` from `contentWindow.screen` and computed `screenWidth` / `screenHeight` from `effectiveScreen?.width` / `height`. As soon as Qt flipped `contentWindow.screen` back to Monitor A, centering jumped to Monitor A's coordinates on Monitor B's surface.

## Why It Appears Random / Hard to Reproduce

The trigger is **one-shot per `dms` process lifetime (or per monitor disconnect/reconnect)**:

1. **Open #1 on Monitor A:** Hyprland adds `A` to `m_enteredOutputs` (`[A]`) and sends `wl_surface.enter(A)`.
2. **Open #2 (first open on Monitor B):** Hyprland adds `B` (`[A, B]`) and sends `wl_surface.enter(B)` -> Qt runs `oldestEnteredScreen()` -> yanks `contentWindow.screen` back to `A` -> **bug occurs**.
3. **Open #3+ on Monitor B:** `B` is already in Hyprland's `m_enteredOutputs`, so `CWLSurfaceResource::enter(B)` returns early without sending `wl_surface.enter(B)` -> Qt never re-runs `handleScreensChanged()` -> `contentWindow.screen` stays `B` -> **centered for the rest of the session**.

It only recurs after a reboot, `dms.service` restart, or a display power-off/reconnect (which removes the output from `m_enteredOutputs` so the next open on that monitor triggers `enter` again). Opening on Monitor B first after boot and then moving to Monitor A causes the mirror image once on Monitor A.

## Local Fix

Mitigated generically (no hardcoded monitor names or resolutions) by [11-modal-screen-sync.patch](../common/.config/dms/patches/11-modal-screen-sync.patch), applied automatically before `dms.service` starts via [dms-patch-shell](../common/.local/bin/dms-patch-shell):

- Tracks `_assignedScreen` explicitly whenever `DModalHost.qml` or `DLauncherV2ModalHost.qml` opens on a target screen, so `effectiveScreen` prefers the requested screen instead of letting Qt's stale `contentWindow.screen` hijack it.
- Uses the actual compositor-configured `contentWindow.width` / `contentWindow.height` once `frameGate.ready` is true, guaranteeing centering always matches the real layer surface dimensions without pre-configure flicker.
- Clears/updates `_assignedScreen` in `onQuickshellScreensChanged` if that monitor disappears (hotplug/DPMS/disconnect), preventing dangling screen references.

## Reproducing / Verifying After Updates

To check whether the underlying runtime/compositor interaction is still present (without touching your running session), run a minimal `//@ pragma RenderControl` `PanelWindow` via `dms qs` that opens on Monitor A, hides, then switches `screen` to Monitor B and opens:

- **Underlying bug still present:** under `WAYLAND_DEBUG=1`, `zwlr_layer_surface_v1.destroy()` is not accompanied by `wl_surface.leave(A)` or `wl_surface.destroy()`, and upon `wl_surface.enter(B)`, `PanelWindow.screen` flips back to Monitor A while `PanelWindow.width` / `height` remain Monitor B's dimensions.
- **Patch compatibility check:** run from `~/dotfiles`:
  ```bash
  env -u QT_QPA_PLATFORMTHEME -u QT_QPA_PLATFORMTHEME_QT6 ./tests/dms.sh
  ```

## When This Local Patch Can Be Retired

You can drop `11-modal-screen-sync.patch` once **any** of these land upstream in your installed packages:

1. **`dux-shell`:** `DModalHost.qml` and `DLauncherV2ModalHost.qml` stop relying solely on `contentWindow.screen` for `effectiveScreen` / surface centering.
2. **`dux-qt-runtime`:** `WlrLayershell::setScreen()` recreates the backing window (fresh `wl_surface`) when switching to a different screen under `RenderControl`, rather than reusing the old `wl_surface` across outputs.
3. **`Hyprland`:** `CLayerSurface::onUnmap()` (or `CLayerSurface::onMap()` on output change) emits `wl_surface.leave` for outputs the layer surface is no longer on.

Note that even if only #2 or #3 lands, keeping the patch until `dms-patch-shell` reports it no longer applies (or removing it manually after verifying) is harmless.
