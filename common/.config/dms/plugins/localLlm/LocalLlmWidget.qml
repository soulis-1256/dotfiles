pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "local-llm"

    readonly property bool isLiveInstance: pluginId !== ""
    readonly property var daemon: isLiveInstance ? (PluginService.pluginDaemonInstances["localLlm"] ?? null) : null
    readonly property string serverState: daemon?.serverState ?? "off"
    readonly property var telemetry: daemon?.telemetry ?? ({})
    readonly property var vram: telemetry?.vram ?? ({})
    readonly property var models: daemon?.models ?? []
    readonly property var selectedModel: daemon?.selectedModelObj ?? null
    readonly property bool isTransitioning: daemon?.isTransitioning ?? false
    readonly property bool isWorking: daemon?.isWorking ?? false
    readonly property bool isLive: daemon?.isLive ?? false
    readonly property bool isRunningOrLoading: daemon?.isRunningOrLoading ?? false

    readonly property real barIconPx: Theme.barIconSize(root.barThickness, -4, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property real barTextPx: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
    readonly property real liveTps: daemon?.effectiveDecodeTps ?? 0

    readonly property string barMetricText: {
        if (serverState === "generating" && liveTps > 0)
            return (liveTps >= 10 ? Math.round(liveTps) : liveTps.toFixed(1)) + " t/s";
        if (serverState === "prefilling") {
            const prog = telemetry?.prefill_progress;
            if (prog !== null && prog !== undefined && prog > 0)
                return "PP " + Math.min(100, Math.round(prog * 100)) + "%";
        }
        return "";
    }

    readonly property string barMetricTextShort: {
        if (serverState === "generating" && liveTps > 0)
            return liveTps >= 10 ? String(Math.round(liveTps)) : liveTps.toFixed(1);
        if (serverState === "prefilling") {
            const prog = telemetry?.prefill_progress;
            if (prog !== null && prog !== undefined && prog > 0)
                return Math.min(100, Math.round(prog * 100)) + "%";
        }
        return "";
    }

    // ─── Control Center Split Tile ───
    ccWidgetIcon: {
        switch (serverState) {
        case "generating":
        case "prefilling":
            return "speed";
        case "loading":
        case "switching":
            return "sync";
        case "stopping":
            return "power_settings_new";
        case "failed":
            return "error_outline";
        default:
            return "network_intelligence";
        }
    }

    ccWidgetPrimaryText: daemon?.runningName || selectedModel?.name || "Local LLM"

    ccWidgetSecondaryText: {
        const elapsed = daemon?.transitionElapsedSec ?? 0;
        const elapsedStr = elapsed > 0 ? (" · " + elapsed + "s") : "";
        switch (serverState) {
        case "generating": {
            return liveTps > 0 ? ("Generating · " + liveTps.toFixed(1) + " t/s") : "Generating…";
        }
        case "prefilling": {
            const prog = telemetry?.prefill_progress;
            const pct = (prog !== null && prog !== undefined) ? (" " + Math.round(prog * 100) + "%") : "";
            const tps = telemetry?.prefill_tps ? (" · " + Math.round(telemetry.prefill_tps) + " t/s") : "";
            return "Prefilling" + pct + tps;
        }
        case "loading":
            return (daemon?.stage || "Loading model…") + elapsedStr;
        case "switching":
            return (daemon?.stage || "Switching…") + elapsedStr;
        case "stopping":
            return "Stopping…" + elapsedStr;
        case "ready": {
            const parts = ["Ready"];
            if (vram?.available && vram?.used_gib !== null && vram?.used_gib !== undefined)
                parts.push(vram.used_gib.toFixed(1) + "/" + (vram.total_gib ?? 0).toFixed(0) + " GiB");
            if (telemetry?.ctx_total > 0 && telemetry?.ctx_used > 0 && daemon)
                parts.push(daemon.formatTokens(telemetry.ctx_used) + "/" + daemon.formatTokens(telemetry.ctx_total));
            else if (daemon?.runningCtxShort)
                parts.push(daemon.runningCtxShort);
            return parts.join(" · ");
        }
        case "failed":
            return "Failed · tap for logs";
        default: {
            const ctxStr = daemon?.selectedCtxShort || "";
            return ctxStr ? ("Off · " + ctxStr) : "Off";
        }
        }
    }

    ccWidgetIsActive: isLive
    ccWidgetIsToggle: true
    ccDetailHeight: 540
    popoutWidth: 440

    onCcWidgetToggled: {
        if (!isLiveInstance)
            return;
        daemon?.toggle();
    }

    onCcWidgetExpanded: {
        if (!isLiveInstance)
            return;
        daemon?.refreshNow();
    }

    // Right-click on the bar icon = instant start/stop toggle
    pillRightClickAction: () => {
        if (root.isLiveInstance)
            root.daemon?.toggle();
    }

    // ─── Dux Bar Pill (icon-only idle, smooth reveal of live TPS / prefill when active) ───
    horizontalBarPill: Component {
        Item {
            id: hPill

            readonly property real iconSlotWidth: Math.max(root.barIconPx + Theme.spacingXS, root.barIconPx)
            readonly property bool showMetric: !root.isTransitioning && root.isWorking && (root.barMetricText !== "" || _wasExpanded)
            property bool _wasExpanded: false
            property string _displayMetric: ""
            property bool _ready: false

            function _syncMetric() {
                if (!root.isWorking || root.isTransitioning) {
                    _wasExpanded = false;
                    return;
                }
                if (root.barMetricText !== "") {
                    _displayMetric = root.barMetricText;
                    _wasExpanded = true;
                }
            }

            Component.onCompleted: {
                _syncMetric();
                _ready = true;
            }

            Connections {
                target: root
                function onBarMetricTextChanged() {
                    hPill._syncMetric();
                }
                function onIsWorkingChanged() {
                    hPill._syncMetric();
                }
                function onIsTransitioningChanged() {
                    hPill._syncMetric();
                }
            }

            StyledTextMetrics {
                id: metricBaseline
                font.pixelSize: root.barTextPx
                text: "99 t/s"
            }

            readonly property real textSlotWidth: Math.ceil(Math.max(metricBaseline.width, hMetricText.implicitWidth))
            readonly property real targetMetricWidth: showMetric ? (Theme.spacingXXS + textSlotWidth + Theme.spacingXXS) : 0

            property real animatedMetricWidth: targetMetricWidth
            Behavior on animatedMetricWidth {
                enabled: hPill._ready && !Theme.reduceMotion && root.surfaceLive
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveSlowEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
                }
            }

            implicitWidth: Math.round(iconSlotWidth + animatedMetricWidth)
            implicitHeight: root.widgetThickness

            Item {
                id: hIconSlot
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: hPill.iconSlotWidth
                height: parent.height

                DSpinner {
                    anchors.centerIn: parent
                    size: Math.max(14, root.barIconPx - 2)
                    strokeWidth: 2
                    color: root.serverState === "stopping" ? Theme.warning : Theme.primary
                    visible: root.isTransitioning
                    running: visible && root.surfaceLive
                }

                DIcon {
                    id: hIcon
                    anchors.centerIn: parent
                    visible: !root.isTransitioning
                    name: root.serverState === "failed" ? "error_outline" : "network_intelligence"
                    size: root.barIconPx
                    filled: root.isLive
                    color: {
                        if (root.serverState === "failed")
                            return Theme.error;
                        if (root.isLive)
                            return Theme.primary;
                        return Theme.widgetInactiveIconColor;
                    }

                    DBlink {
                        target: hIcon
                        running: root.isWorking && !root.isTransitioning && root.surfaceLive
                    }
                }
            }

            Item {
                id: hMetricClip
                anchors.left: hIconSlot.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.round(hPill.animatedMetricWidth))
                height: parent.height
                clip: true
                visible: width > 0

                StyledText {
                    id: hMetricText
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingXXS
                    anchors.verticalCenter: parent.verticalCenter
                    text: hPill._displayMetric
                    font.pixelSize: root.barTextPx
                    color: Theme.widgetTextColor
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    opacity: hPill.showMetric ? 1.0 : 0.0
                }
            }
        }
    }

    verticalBarPill: Component {
        Item {
            id: vPill

            readonly property real iconSlotHeight: Math.max(root.barIconPx + Theme.spacingXS, root.barIconPx)
            readonly property bool showMetric: !root.isTransitioning && root.isWorking && (root.barMetricTextShort !== "" || _wasExpanded)
            property bool _wasExpanded: false
            property string _displayMetric: ""
            property bool _ready: false

            function _syncMetric() {
                if (!root.isWorking || root.isTransitioning) {
                    _wasExpanded = false;
                    return;
                }
                if (root.barMetricTextShort !== "") {
                    _displayMetric = root.barMetricTextShort;
                    _wasExpanded = true;
                }
            }

            Component.onCompleted: {
                _syncMetric();
                _ready = true;
            }

            Connections {
                target: root
                function onBarMetricTextShortChanged() {
                    vPill._syncMetric();
                }
                function onIsWorkingChanged() {
                    vPill._syncMetric();
                }
                function onIsTransitioningChanged() {
                    vPill._syncMetric();
                }
            }

            readonly property real targetMetricHeight: showMetric ? Math.ceil(vMetricText.implicitHeight + Theme.spacingXXS) : 0

            property real animatedMetricHeight: targetMetricHeight
            Behavior on animatedMetricHeight {
                enabled: vPill._ready && !Theme.reduceMotion && root.surfaceLive
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveSlowEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
                }
            }

            implicitWidth: root.widgetThickness
            implicitHeight: Math.round(iconSlotHeight + animatedMetricHeight)

            Item {
                id: vIconSlot
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                height: vPill.iconSlotHeight

                DSpinner {
                    anchors.centerIn: parent
                    size: Math.max(14, root.barIconPx - 2)
                    strokeWidth: 2
                    color: root.serverState === "stopping" ? Theme.warning : Theme.primary
                    visible: root.isTransitioning
                    running: visible && root.surfaceLive
                }

                DIcon {
                    id: vIcon
                    anchors.centerIn: parent
                    visible: !root.isTransitioning
                    name: root.serverState === "failed" ? "error_outline" : "network_intelligence"
                    size: root.barIconPx
                    filled: root.isLive
                    color: {
                        if (root.serverState === "failed")
                            return Theme.error;
                        if (root.isLive)
                            return Theme.primary;
                        return Theme.widgetInactiveIconColor;
                    }

                    DBlink {
                        target: vIcon
                        running: root.isWorking && !root.isTransitioning && root.surfaceLive
                    }
                }
            }

            Item {
                id: vMetricClip
                anchors.top: vIconSlot.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                height: Math.max(0, Math.round(vPill.animatedMetricHeight))
                clip: true
                visible: height > 0

                StyledText {
                    id: vMetricText
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.spacingXXS
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: vPill._displayMetric
                    font.pixelSize: Math.max(9, root.barTextPx - 2)
                    color: Theme.widgetTextColor
                    wrapMode: Text.NoWrap
                    elide: Text.ElideNone
                    opacity: vPill.showMetric ? 1.0 : 0.0
                }
            }
        }
    }

    // ─── Bar Pill Popout (reuses the exact native Control Center panel) ───
    popoutContent: Component {
        Item {
            id: popoutWrap

            property var closePopout: null
            property var parentPopout: null

            readonly property real maxBodyHeight: 620
            implicitWidth: 408
            implicitHeight: popHeader.height + Theme.spacingS + Math.min(maxBodyHeight, popPanel.implicitHeight)

            Component.onCompleted: root.daemon?.registerConsole(true)
            Component.onDestruction: root.daemon?.registerConsole(false)

            // Native CcDetailBand-style header
            Item {
                id: popHeader
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: CcMetrics.detailHeaderHeight

                StyledText {
                    anchors.left: parent.left
                    anchors.leftMargin: CcMetrics.rowPaddingH
                    anchors.right: popCloseBtn.left
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Local LLM"
                    font.pixelSize: CcMetrics.detailTitleSize
                    font.weight: Theme.fontWeightMedium
                    color: Theme.surfaceText
                    elide: Text.ElideRight
                }

                DActionButton {
                    id: popCloseBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: CcMetrics.headerActionSize
                    iconName: "close"
                    iconSize: CcMetrics.headerActionIconSize
                    iconColor: Theme.surfaceText
                    Accessible.name: "Close"
                    onClicked: {
                        if (typeof popoutWrap.closePopout === "function")
                            popoutWrap.closePopout();
                    }
                }
            }

            DFlickable {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: popHeader.bottom
                anchors.topMargin: Theme.spacingS
                anchors.bottom: parent.bottom
                contentHeight: popPanel.implicitHeight
                clip: true

                LocalLlmPanel {
                    id: popPanel
                    width: parent.width
                    daemon: root.daemon
                }
            }
        }
    }

    // ─── Native Control Center Detail Page (exact same shared panel) ───
    ccDetailContent: Component {
        Item {
            id: detailWrap

            Component.onCompleted: root.daemon?.registerConsole(true)
            Component.onDestruction: root.daemon?.registerConsole(false)

            DFlickable {
                anchors.fill: parent
                contentHeight: ccPanel.implicitHeight
                clip: true

                LocalLlmPanel {
                    id: ccPanel
                    width: parent.width
                    daemon: root.daemon
                }
            }
        }
    }

    // ─── Expanded Tile Quick Switcher (when tile resized tall) ───
    ccExpandedContent: Component {
        CcTileActions {
            actions: root.models.map(m => ({
                text: m.quant ? (m.name + " · " + m.quant) : m.name,
                icon: m.id === (root.daemon?.runningModelId ?? "") && root.isRunningOrLoading ? "check_circle" : "network_intelligence",
                active: m.id === (root.daemon?.runningModelId ?? "") && root.isRunningOrLoading,
                enabled: m.available,
                trigger: () => {
                    if (root.isRunningOrLoading && m.id !== (root.daemon?.runningModelId ?? ""))
                        root.daemon?.switchModel(m.id);
                    else if (!root.isRunningOrLoading)
                        root.daemon?.start(m.id);
                }
            }))
        }
    }
}
