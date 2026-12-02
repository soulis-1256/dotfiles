import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import qs.Services
import "../Common/WorkspaceModel.js" as WorkspaceModel

// Delays grab release so keyboardFocus=None commits before the grab dies,
// keeping Hyprland from handing focus back to the closing surface (#2577)
HyprlandFocusGrab {
    id: root

    property bool wanted: false
    property bool _held: false
    property bool _compositorCleared: false
    property var _restoreToplevel: null
    property string _restoreWorkspace: ""
    property string _restoreSpecials: ""
    readonly property Toplevel liveToplevel: ToplevelManager.activeToplevel

    function _specialsSignature() {
        const map = CompositorService.hyprlandVisibleSpecialWorkspaces;
        if (!map)
            return "";
        return Object.keys(map).sort().map(k => k + "=" + map[k]).join(";");
    }

    property Timer _releaseTimer: Timer {
        interval: 50
        onTriggered: {
            root._held = false;
            root.active = false;
            // Restoring a toplevel from another workspace (or underneath a newly opened
            // special workspace / newly focused window) would yank focus back and close
            // scratchpads (#2963).
            const workspaceChanged = String(WorkspaceModel.hyprlandKey(Hyprland.focusedWorkspace)) !== root._restoreWorkspace;
            const specialsChanged = root._specialsSignature() !== root._restoreSpecials;
            const toplevelChanged = !!root.liveToplevel && root.liveToplevel !== root._restoreToplevel;
            root._restoreToplevel = (root._compositorCleared || workspaceChanged || specialsChanged || toplevelChanged) ? null : KeyboardFocus.restoreToplevel(root._restoreToplevel);
        }
    }

    onWantedChanged: _sync()
    // Don't restore a window the user already left while the grab was held
    // (including during the 50ms release window after launching/focusing an app).
    onLiveToplevelChanged: {
        if (!_held || !liveToplevel || liveToplevel === _restoreToplevel)
            return;
        _restoreToplevel = null;
    }
    Component.onCompleted: _sync()

    function _sync() {
        if (!wanted) {
            if (_held)
                _releaseTimer.restart();
            return;
        }
        _releaseTimer.stop();
        _held = true;
        _compositorCleared = false;
        _restoreToplevel = KeyboardFocus.captureActiveToplevel();
        _restoreWorkspace = String(WorkspaceModel.hyprlandKey(Hyprland.focusedWorkspace));
        _restoreSpecials = _specialsSignature();
        active = true;
    }

    onCleared: _compositorCleared = true
}
