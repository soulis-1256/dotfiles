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
            return "auto_awesome";
        }
    }

    ccWidgetPrimaryText: daemon?.runningName || selectedModel?.name || "Local LLM"

    ccWidgetSecondaryText: {
        const elapsed = daemon?.transitionElapsedSec ?? 0;
        const elapsedStr = elapsed > 0 ? (" · " + elapsed + "s") : "";
        switch (serverState) {
        case "generating": {
            const tps = telemetry?.live_decode_tps;
            return tps ? ("Generating · " + tps.toFixed(1) + " t/s") : "Generating…";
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

    // ─── Icon-Only Dux Bar Pill (no text label, native ControlCenterButton icon feel) ───
    horizontalBarPill: Component {
        Item {
            implicitWidth: Math.max(root.barIconPx + Theme.spacingXS, root.barIconPx)
            implicitHeight: root.widgetThickness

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
                name: root.serverState === "failed" ? "error_outline" : "auto_awesome"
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
    }

    verticalBarPill: Component {
        Item {
            implicitWidth: root.widgetThickness
            implicitHeight: Math.max(root.barIconPx + Theme.spacingXS, root.barIconPx)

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
                name: root.serverState === "failed" ? "error_outline" : "auto_awesome"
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
                icon: m.id === (root.daemon?.runningModelId ?? "") && root.isRunningOrLoading ? "check_circle" : "auto_awesome",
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
