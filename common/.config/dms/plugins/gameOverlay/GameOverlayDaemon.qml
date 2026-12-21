import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Modules.Plugins
import qs.Widgets

PluginComponent {
    id: root

    readonly property var log: Log.scoped("GameOverlay")
    property var popoutService: null
    readonly property var cc: PopoutService.controlCenterPopout

    signal clockRequested()

    IpcHandler {
        target: "gameOverlay"

        function showClock(): void {
            root.clockRequested();
        }
    }

    Variants {
        model: SettingsData.getFilteredScreens("osd")

        DOSD {
            id: clockOsd
            osdKind: "gameClock"
            autoHideInterval: 2000
            osdWidth: Theme.fontSizeDisplay * 4.5
            osdHeight: Theme.fontSizeDisplay * 2

            Connections {
                target: root
                // DOSD.show() only resets the timer while the clock is visible.
                function onClockRequested() { clockOsd.show(); }
            }

            content: StyledText {
                SystemClock {
                    id: clock
                    precision: SystemClock.Minutes
                }

                text: Qt.formatTime(clock.date, "HH:mm")
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeDisplay
                font.weight: Theme.fontWeightMedium
                font.features: ({ "tnum": 1 })
            }
        }
    }

    readonly property var ccTargetScreen: cc ? (cc.triggerScreen ?? cc.screen ?? CompositorService.getFocusedScreen()) : CompositorService.getFocusedScreen()
    readonly property string ccScreenName: ccTargetScreen ? (ccTargetScreen.name ?? "") : ""
    readonly property bool overlayActive: cc !== null && (cc.shouldBeVisible || cc.isClosing) && !cc.anyModalOpen && root.hasFullscreenOnTargetScreen
    readonly property bool exclusiveActive: cc !== null && cc.shouldBeVisible && cc.customKeyboardFocus === WlrKeyboardFocus.Exclusive
    readonly property var dismissWindow: (cc && cc.contentWindow && cc.contentWindow.dismissWindows && cc.contentWindow.dismissWindows.length > 0)
        ? cc.contentWindow.dismissWindows[0]
        : null

    property string _pendingFocusWindow: ""
    property string _pendingFocusMonitor: ""

    readonly property bool hasFullscreenOnTargetScreen: {
        const targetScreen = root.ccTargetScreen;
        const screenName = root.ccScreenName;

        if (typeof Hyprland !== "undefined" && Hyprland.toplevels?.values) {
            const monitor = (Hyprland.monitors?.values && screenName)
                ? Hyprland.monitors.values.find(m => m.name === screenName)
                : (Hyprland.focusedMonitor ?? null);
            const activeWsId = monitor?.activeWorkspace?.id;
            const targetMonId = monitor?.id ?? monitor?.lastIpcObject?.id ?? null;

            for (const t of Hyprland.toplevels.values) {
                const monName = t.monitor?.name ?? "";
                if (screenName && monName) {
                    if (monName !== screenName)
                        continue;
                } else if (targetMonId !== null && t.lastIpcObject?.monitor !== undefined && t.lastIpcObject.monitor !== targetMonId) {
                    continue;
                }
                if (activeWsId !== undefined && activeWsId !== null) {
                    const tWsId = t.workspace?.id ?? t.lastIpcObject?.workspace?.id;
                    if (tWsId !== undefined && tWsId !== null && tWsId !== activeWsId)
                        continue;
                }
                const fs = t.lastIpcObject?.fullscreen;
                const fsc = t.lastIpcObject?.fullscreenClient;
                if (fs === 2 || fs === 3 || fs === true || fsc === 2 || fsc === 3)
                    return true;
            }
            return false;
        }
        if (typeof CompositorService !== "undefined" && CompositorService.fullscreenToplevelOnScreen)
            return CompositorService.fullscreenToplevelOnScreen(targetScreen);
        return false;
    }

    function _findWindowAtPoint(screenName, localX, localY) {
        if (typeof Hyprland === "undefined" || !Hyprland.toplevels?.values)
            return "";

        const monitor = (Hyprland.monitors?.values ? Hyprland.monitors.values.find(m => m.name === screenName) : null) ?? null;
        const monX = monitor?.x ?? monitor?.lastIpcObject?.x ?? 0;
        const monY = monitor?.y ?? monitor?.lastIpcObject?.y ?? 0;
        const gx = monX + localX;
        const gy = monY + localY;

        const specialWsId = monitor?.lastIpcObject?.specialWorkspace?.id;
        const activeWsId = (specialWsId && specialWsId !== 0)
            ? specialWsId
            : (monitor?.activeWorkspace?.id ?? monitor?.lastIpcObject?.activeWorkspace?.id ?? null);

        let bestAddr = "";
        let bestRank = -1;
        let bestFocusHistory = 1e9;

        for (const t of Hyprland.toplevels.values) {
            const ipc = t.lastIpcObject;
            if (!ipc || ipc.mapped === false || ipc.hidden === true)
                continue;

            const isPinned = ipc.pinned === true;
            if (isPinned) {
                const monName = t.monitor?.name ?? "";
                if (monName && monName !== screenName)
                    continue;
            } else if (activeWsId !== null) {
                const tWsId = t.workspace?.id ?? ipc.workspace?.id;
                if (tWsId !== activeWsId)
                    continue;
            }

            const at = ipc.at;
            const size = ipc.size;
            if (!at || !size || at.length < 2 || size.length < 2)
                continue;
            if (gx < at[0] || gx > at[0] + size[0] || gy < at[1] || gy > at[1] + size[1])
                continue;

            const rank = isPinned ? 2 : (ipc.floating ? 1 : 0);
            const focusHistory = ipc.focusHistoryID ?? 1e8;
            if (rank > bestRank || (rank === bestRank && focusHistory < bestFocusHistory)) {
                bestRank = rank;
                bestFocusHistory = focusHistory;
                bestAddr = ipc.address || t.address || "";
            }
        }
        return bestAddr;
    }

    function dismissAndFocusScreen(screenName, localX, localY) {
        _pendingFocusWindow = _findWindowAtPoint(screenName, localX, localY);
        _pendingFocusMonitor = screenName;
        if (cc && cc.shouldBeVisible)
            cc.close();
        _focusTransferTimer.restart();
    }

    Timer {
        id: _focusTransferTimer
        interval: 40
        repeat: false
        onTriggered: {
            const winAddr = root._pendingFocusWindow;
            const monName = root._pendingFocusMonitor;
            root._pendingFocusWindow = "";
            root._pendingFocusMonitor = "";

            if (winAddr) {
                if (typeof HyprlandService !== "undefined" && HyprlandService.luaConfigActive)
                    HyprlandService.focusWindow(winAddr);
                else if (typeof Hyprland !== "undefined")
                    Hyprland.dispatch("focuswindow address:" + (winAddr.startsWith("0x") ? winAddr : "0x" + winAddr));
            } else if (monName) {
                if (typeof HyprlandService !== "undefined" && HyprlandService.luaConfigActive)
                    HyprlandService.focusMonitor(monName);
                else if (typeof Hyprland !== "undefined")
                    Hyprland.dispatch("focusmonitor " + monName);
            }
        }
    }

    // Fullscreen games keep an active pointer constraint that Hyprland will not
    // hit-test overlays against. Exclusive keyboard on the overlay surface drops
    // that constraint so Control Center receives mouse focus over games, and
    // clicking outside dismisses it back to the game.
    Binding {
        target: root.cc
        property: "customKeyboardFocus"
        value: WlrKeyboardFocus.Exclusive
        when: root.cc !== null && root.cc.shouldBeVisible && !root.cc.anyModalOpen && root.hasFullscreenOnTargetScreen
        restoreMode: Binding.RestoreBindingOrValue
    }

    // Hyprland renders real fullscreen (fs=2) windows above the Top layer.
    // DPopoutSurface derives its WlrLayershell.layer from DPopoutHost.effectivePopoutLayer
    // (which reads cc.triggerUsesOverlayLayer) when attaching via showSurfaceAction,
    // after shouldBeVisible flips true and setTriggerPosition() has already run.
    // Keep it elevated through isClosing so the close animation stays above fullscreen.
    Binding {
        target: root.cc
        property: "triggerUsesOverlayLayer"
        value: true
        when: root.overlayActive
        restoreMode: Binding.RestoreBindingOrValue
    }

    // Re-assert overlay layer if setTriggerPosition() runs while already visible.
    Connections {
        target: root.cc
        function onTriggerUsesOverlayLayerChanged() {
            if (root.overlayActive && root.cc && !root.cc.triggerUsesOverlayLayer)
                root.cc.triggerUsesOverlayLayer = true;
        }
    }

    // Non-Hyprland compositors with bounded popout surfaces use a separate
    // dismissal surface; mirror Exclusive focus onto it when present so outside
    // clicks still dismiss the Control Center cleanly.
    Binding {
        target: root.dismissWindow
        property: "WlrLayershell.keyboardFocus"
        value: WlrKeyboardFocus.Exclusive
        when: root.dismissWindow !== null && root.exclusiveActive
        restoreMode: Binding.RestoreBindingOrValue
    }

    // While Control Center holds Exclusive keyboard over a fullscreen game,
    // Hyprland blocks pointer clicks from reaching windows on other monitors.
    // Catch clicks on every other output, dismiss Control Center, and focus the
    // clicked window (or monitor) so one click transfers keyboard focus cleanly.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: otherScreenCatcher
            required property var modelData

            readonly property string catcherScreenName: modelData?.name ?? ""
            readonly property bool activeOnOtherScreen: root.exclusiveActive && catcherScreenName !== "" && catcherScreenName !== root.ccScreenName

            screen: modelData
            visible: activeOnOtherScreen
            color: "transparent"
            updatesEnabled: false
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "dms:game-overlay:clickcatcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusiveZone: -1
            WlrLayershell.keyboardFocus: activeOnOtherScreen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Item {
                anchors.fill: parent
                focus: otherScreenCatcher.visible
                Keys.onEscapePressed: root.cc?.close()
            }

            MouseArea {
                anchors.fill: parent
                enabled: otherScreenCatcher.visible
                hoverEnabled: false
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressed: mouse => {
                    root.dismissAndFocusScreen(otherScreenCatcher.catcherScreenName, mouse.x, mouse.y);
                }
            }
        }
    }
}
