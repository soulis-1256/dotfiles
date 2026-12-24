pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets

Column {
    id: panel

    property var daemon: null
    property bool logsExpanded: false
    property int localCtxIndex: 0
    property string _syncedModelId: ""
    property int _syncedCtx: -1
    property int _pendingCtx: -1
    property var engramOptions: []
    property var engramOptionValues: []
    property string _syncedEngramSig: ""

    readonly property string state: daemon?.serverState ?? "off"
    readonly property var tel: daemon?.telemetry ?? ({})
    readonly property var vram: tel?.vram ?? ({})
    readonly property var models: daemon?.models ?? []
    readonly property var selModel: daemon?.selectedModelObj ?? null
    readonly property string selModelId: selModel?.id ?? ""
    readonly property int backendCtx: selModel?.settings?.ctx ?? selModel?.default_ctx ?? 8192
    readonly property var logs: daemon?.recentLogs ?? []
    readonly property bool isTransitioning: daemon?.isTransitioning ?? false
    readonly property bool isWorking: daemon?.isWorking ?? false
    readonly property bool isLive: daemon?.isLive ?? false
    readonly property bool isRunningOrLoading: daemon?.isRunningOrLoading ?? false

    readonly property var ctxSteps: selModel?.ctx_steps ?? [4096, 8192, 16384, 32768]
    readonly property int previewCtx: {
        const steps = ctxSteps;
        if (!steps || steps.length === 0)
            return 8192;
        const idx = Math.max(0, Math.min(localCtxIndex, steps.length - 1));
        return steps[idx];
    }
    readonly property string activeKvQuant: selModel?.settings?.kv_quant ?? "q8_0"
    readonly property var modelEngrams: selModel?.engrams ?? []
    readonly property string activeEngramPath: selModel?.settings?.engram_path ?? ""
    readonly property string engramSig: {
        const list = modelEngrams;
        if (!list || list.length === 0)
            return "";
        return list.map(e => (e.path || "bundled") + "=" + (e.label || "")).join("|");
    }
    readonly property var activeEngramObj: {
        const list = modelEngrams;
        for (let i = 0; i < list.length; i++) {
            if ((list[i].path || "") === activeEngramPath)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    function _syncEngramOptions() {
        if (engramSig === _syncedEngramSig)
            return;
        _syncedEngramSig = engramSig;
        const list = modelEngrams;
        engramOptions = list.map(e => e.label || e.quant || "Bundled");
        engramOptionValues = list.map(e => e.path || "bundled");
    }

    function _indexForCtx(ctxVal) {
        const steps = ctxSteps;
        let best = 0;
        let bestDiff = Infinity;
        for (let i = 0; i < steps.length; i++) {
            const diff = Math.abs(steps[i] - ctxVal);
            if (diff < bestDiff) {
                bestDiff = diff;
                best = i;
            }
        }
        return best;
    }

    function _syncCtxFromBackend() {
        if (!selModelId)
            return;
        if (selModelId !== _syncedModelId) {
            _syncedModelId = selModelId;
            _syncedCtx = backendCtx;
            _pendingCtx = -1;
            localCtxIndex = _indexForCtx(backendCtx);
            return;
        }
        if (backendCtx === _syncedCtx)
            return;
        if (_pendingCtx >= 0) {
            if (backendCtx === _pendingCtx) {
                _syncedCtx = backendCtx;
                _pendingCtx = -1;
            }
            return;
        }
        _syncedCtx = backendCtx;
        if (!ctxSlider.isDragging) {
            localCtxIndex = _indexForCtx(backendCtx);
        }
    }

    readonly property string stateIcon: {
        switch (state) {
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

    readonly property string statusHeading: {
        const elapsed = daemon?.transitionElapsedSec ?? 0;
        const elapsedStr = elapsed > 0 ? (" · " + elapsed + "s") : "";
        switch (state) {
        case "generating": {
            const tps = daemon?.effectiveDecodeTps ?? 0;
            return tps > 0 ? ("Generating · " + tps.toFixed(1) + " t/s") : "Generating";
        }
        case "prefilling": {
            const p = tel?.prefill_progress;
            return (p !== null && p !== undefined) ? ("Prefilling · " + Math.round(p * 100) + "%") : "Prefilling";
        }
        case "loading":
            return "Loading" + elapsedStr;
        case "switching":
            return "Switching" + elapsedStr;
        case "stopping":
            return "Stopping" + elapsedStr;
        case "ready":
            return daemon?.external ? "Running (external)" : "Running";
        case "failed":
            return "Failed";
        default:
            return "Stopped";
        }
    }

    readonly property string statusDescription: {
        const useRunning = panel.state !== "off" && panel.state !== "failed";
        const name = useRunning
            ? (daemon?.runningName || "Local LLM")
            : (selModel?.name || daemon?.runningName || "Local LLM");
        const quant = useRunning
            ? (daemon?.runningQuant || "")
            : (selModel?.quant || "");
        const idStr = (quant && !name.toUpperCase().includes(quant.toUpperCase()))
            ? (name + " · " + quant)
            : name;
        switch (state) {
        case "generating": {
            const tok = tel?.live_gen_tokens;
            return (tok && tok > 0) ? (idStr + " · " + tok + " tokens") : idStr;
        }
        case "prefilling": {
            const tps = tel?.prefill_tps ? (Math.round(tel.prefill_tps) + " t/s") : "";
            const tok = tel?.prefill_tokens && daemon ? (daemon.formatTokens(tel.prefill_tokens) + " tok") : "";
            return [idStr, tps, tok].filter(s => s && s.length > 0).join(" · ");
        }
        case "loading":
        case "switching":
        case "stopping":
            return daemon?.stage || idStr;
        case "ready": {
            const up = daemon ? daemon.formatUptime(daemon.uptimeSec) : "";
            const ctxStr = daemon?.runningCtxShort || "";
            return [idStr, ctxStr, up ? ("up " + up) : ""].filter(s => s && s.length > 0).join(" · ");
        }
        case "failed":
            return daemon?.errorText || "Instance failed to start";
        default: {
            const ctxStr = daemon?.selectedCtxShort || "";
            return [idStr, ctxStr].filter(s => s && s.length > 0).join(" · ");
        }
        }
    }

    readonly property string kvEstimateSubtitle: {
        const kv = selModel?.kv_arch;
        if (!kv || !daemon)
            return "";
        const kvGib = daemon.estimateKvGib(kv, previewCtx, activeKvQuant);
        const kibTok = daemon.estimateKvKibPerTok(kv, activeKvQuant);
        const parts = ["KV ~" + kvGib.toFixed(2) + " GiB (" + activeKvQuant.toUpperCase() + ")"];
        if (kibTok > 0)
            parts.push(kibTok.toFixed(1) + " KiB/tok");
        if (kv.total_layers > 0) {
            if (kv.swa_layers > 0)
                parts.push(kv.full_attn_layers + "/" + kv.total_layers + " full + " + kv.swa_layers + " SWA");
            else if (kv.recurrent_layers > 0)
                parts.push(kv.full_attn_layers + "/" + kv.total_layers + " full-attn");
            else
                parts.push(kv.total_layers + " layers");
        }
        return parts.join(" · ");
    }

    readonly property string inferenceSummary: {
        const parts = [];
        if (tel?.ctx_total > 0 && daemon) {
            parts.push("KV " + daemon.formatTokens(tel?.ctx_used ?? 0) + " / " + daemon.formatTokens(tel.ctx_total));
        }
        const liveTps = daemon?.effectiveDecodeTps ?? 0;
        if (state === "generating" && liveTps > 0) {
            parts.push("Decode " + liveTps.toFixed(1) + " t/s");
        } else if (tel?.last_eval_tps) {
            parts.push("Last " + tel.last_eval_tps.toFixed(1) + " t/s");
        }
        if (state === "prefilling" && tel?.prefill_tps) {
            parts.push("Prefill " + Math.round(tel.prefill_tps) + " t/s");
        } else if (tel?.last_prompt_tps) {
            parts.push("PP " + Math.round(tel.last_prompt_tps) + " t/s");
        }
        if (tel?.draft_acceptance !== null && tel?.draft_acceptance !== undefined) {
            parts.push("Draft " + Math.round(tel.draft_acceptance) + "%");
        }
        return parts.length > 0 ? parts.join(" · ") : "Waiting for requests";
    }

    readonly property string inferenceBadge: {
        const liveTps = daemon?.effectiveDecodeTps ?? 0;
        if (state === "generating" && liveTps > 0)
            return liveTps.toFixed(1) + " t/s";
        if (state === "prefilling" && tel?.prefill_progress !== null && tel?.prefill_progress !== undefined)
            return Math.round(tel.prefill_progress * 100) + "%";
        if (tel?.ctx_total > 0)
            return (tel?.ctx_percent ?? 0) + "% KV";
        return "";
    }

    function capLabel(cap) {
        switch (cap) {
        case "vision":
            return "Vision";
        case "mtp":
            return "MTP";
        case "dspark":
            return "DSpark";
        case "draft":
            return "Draft";
        case "lora":
            return "LoRA";
        case "engram":
            return "Engram";
        case "moe":
            return "MoE";
        case "hybrid":
            return "Hybrid";
        default:
            return cap;
        }
    }

    spacing: CcMetrics.detailContentGap

    Component.onCompleted: {
        if (state === "failed")
            logsExpanded = true;
        _syncCtxFromBackend();
        _syncEngramOptions();
    }

    onStateChanged: {
        if (state === "failed")
            logsExpanded = true;
    }

    onSelModelIdChanged: _syncCtxFromBackend()
    onBackendCtxChanged: _syncCtxFromBackend()
    onEngramSigChanged: _syncEngramOptions()

    Timer {
        id: pendingCtxTimeout
        interval: 2500
        repeat: false
        onTriggered: {
            panel._pendingCtx = -1;
            panel._syncCtxFromBackend();
        }
    }

    CcEmptyState {
        visible: panel.models.length === 0
        iconName: "network_intelligence"
        title: "No GGUF models found in ~/models"
    }

    // ─── Group 1: Server Power, Context Slider, KV Quant, Optional LoRA, Endpoint ───
    CcGroup {
        visible: panel.models.length > 0

        CcToggleRow {
            iconName: panel.stateIcon
            iconColor: {
                if (panel.state === "failed")
                    return Theme.error;
                if (panel.isRunningOrLoading)
                    return Theme.primary;
                return Theme.surfaceText;
            }
            text: panel.statusHeading
            description: panel.statusDescription
            descriptionColor: panel.state === "failed" ? Theme.error : Theme.surfaceVariantText
            checked: panel.isRunningOrLoading
            toggling: panel.state === "stopping"
            enabled: panel.state !== "stopping" && (panel.isRunningOrLoading || (panel.selModel?.available ?? false))
            onToggled: checked => {
                if (checked)
                    panel.daemon?.start();
                else
                    panel.daemon?.stop();
            }

            accessory: DActionButton {
                visible: panel.isLive
                buttonSize: Theme.buttonHeightXS
                iconSize: Theme.iconSizeSmall
                iconName: "refresh"
                iconColor: Theme.surfaceText
                Accessible.name: "Restart server"
                anchors.verticalCenter: parent.verticalCenter
                onClicked: panel.daemon?.restart()
            }

            body: Column {
                id: progressBody
                width: parent.width
                visible: panel.isWorking || panel.isTransitioning
                spacing: Theme.spacingXXS

                readonly property bool hasDeterminatePrefill: panel.state === "prefilling"
                    && panel.tel?.prefill_progress !== null
                    && panel.tel?.prefill_progress !== undefined
                    && panel.tel.prefill_progress > 0
                readonly property bool showWave: panel.state === "generating" || hasDeterminatePrefill

                DLinearProgress {
                    width: parent.width
                    visible: !progressBody.showWave
                    indeterminate: true
                    color: panel.state === "stopping" ? Theme.warning : Theme.primary
                    trackColor: Theme.chipSurface
                }

                M3WaveProgress {
                    width: parent.width
                    height: 8
                    visible: progressBody.showWave
                    isPlaying: visible && panel.visible
                    lineWidth: 2
                    amp: 1.8
                    wavelength: 18
                    showPlayhead: false
                    roundEnds: true
                    fillColor: Theme.primary
                    playheadColor: fillColor
                    value: {
                        if (progressBody.hasDeterminatePrefill)
                            return Math.max(0.04, Math.min(1.0, panel.tel.prefill_progress));
                        return 1.0;
                    }
                }
            }
        }

        // Pending apply prompt when model, context, KV quant, or LoRA changed while running
        CcListRow {
            id: pendingRow
            readonly property bool modelChanged: panel.isRunningOrLoading && (panel.daemon?.selectedModelId ?? "") !== (panel.daemon?.runningModelId ?? "")
            visible: panel.daemon?.configDirty ?? false
            iconName: modelChanged ? "swap_horiz" : "refresh"
            iconColor: Theme.primary
            title: modelChanged ? ("Switch to " + (panel.selModel?.name ?? "selected model")) : "Restart to apply changes"
            subtitle: modelChanged
                ? [panel.selModel?.quant ?? "", panel.daemon?.selectedCtxShort ?? ""].filter(s => s && s.length > 0).join(" · ")
                : "Context or runtime setting was updated"

            DButton {
                anchors.verticalCenter: parent.verticalCenter
                buttonHeight: Theme.buttonHeightXS
                text: pendingRow.modelChanged ? "Switch" : "Restart"
                variant: "filled"
                onClicked: {
                    if (pendingRow.modelChanged && panel.selModel)
                        panel.daemon?.switchModel(panel.selModel.id);
                    else
                        panel.daemon?.restart();
                }
            }
        }

        // Context length slider with real-time architecture KV estimate
        CcListRow {
            visible: panel.selModel !== null && panel.ctxSteps.length > 1
            iconName: "layers"
            title: "Context length"
            subtitle: panel.kvEstimateSubtitle
            trailingBadge: panel.daemon ? panel.daemon.formatCtx(panel.previewCtx) : ""
            trailingBadgeColor: Theme.primary

            body: DSlider {
                id: ctxSlider
                width: parent.width
                minimum: 0
                maximum: Math.max(0, panel.ctxSteps.length - 1)
                step: 1
                size: "s"
                showValue: false
                showStops: true
                onSliderValueChanged: newValue => {
                    panel.localCtxIndex = newValue;
                }
                onSliderDragFinished: finalValue => {
                    const idx = Math.max(0, Math.min(finalValue, panel.ctxSteps.length - 1));
                    panel.localCtxIndex = idx;
                    const chosen = panel.ctxSteps[idx];
                    if (panel.selModel && chosen !== panel.backendCtx) {
                        panel._pendingCtx = chosen;
                        pendingCtxTimeout.restart();
                        panel.daemon?.setCtx(panel.selModel.id, chosen);
                    }
                }

                Binding {
                    target: ctxSlider
                    property: "value"
                    value: panel.localCtxIndex
                    when: !ctxSlider.isDragging
                }
            }
        }

        // KV Cache quantization selector
        CcListRow {
            visible: panel.selModel !== null
            iconName: "tune"
            title: "KV cache"
            subtitle: "Precision for attention key/value cache"

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: ["Q8_0", "Q4_0", "F16"]
                optionValues: ["q8_0", "q4_0", "f16"]
                currentValue: panel.activeKvQuant
                onValueChanged: value => {
                    if (!value || !panel.selModel)
                        return;
                    const strVal = String(value);
                    if (strVal !== panel.activeKvQuant) {
                        panel.daemon?.setKvQuant(panel.selModel.id, strVal);
                    }
                }
            }
        }

        // Optional Engram / PLE table selector (shown when extra/external engram tables are discovered)
        CcListRow {
            visible: panel.modelEngrams.length > 1 || (panel.modelEngrams.length === 1 && !!panel.modelEngrams[0].external)
            iconName: "table_chart"
            title: "Engram table"
            subtitle: {
                const e = panel.activeEngramObj;
                if (!e)
                    return "Per-layer n-gram table (SSD lazy)";
                const parts = [];
                if (e.size_gib)
                    parts.push(e.size_gib.toFixed(1) + " GiB");
                parts.push(e.external ? "external · SSD lazy" : "bundled · SSD lazy");
                return parts.join(" · ");
            }
            trailingBadge: panel.modelEngrams.length === 1 ? (panel.activeEngramObj?.quant ?? "") : ""
            trailingBadgeColor: Theme.primary

            DDropdown {
                visible: panel.modelEngrams.length > 1
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: panel.engramOptions
                optionValues: panel.engramOptionValues
                currentValue: panel.activeEngramPath || "bundled"
                onValueChanged: value => {
                    if (!value || !panel.selModel)
                        return;
                    const strVal = String(value);
                    const curVal = panel.activeEngramPath || "bundled";
                    if (strVal !== curVal) {
                        panel.daemon?.setEngram(panel.selModel.id, strVal === "bundled" ? "" : strVal);
                    }
                }
            }
        }

        // Optional LoRA adapter toggle (only shown if a companion adapter .gguf exists in the model's folder)
        CcToggleRow {
            visible: (panel.selModel?.loras?.length ?? 0) > 0
            iconName: "tune"
            text: "LoRA adapter"
            description: (panel.selModel?.loras?.length ?? 0) > 0 ? panel.selModel.loras[0].name : ""
            checked: panel.selModel?.settings?.use_lora ?? false
            onToggled: checked => {
                if (panel.selModel)
                    panel.daemon?.setUseLora(panel.selModel.id, checked);
            }
        }

        // Endpoint row with click-to-copy
        CcListRow {
            iconName: "dns"
            title: "Endpoint"
            subtitle: (panel.daemon?.copiedEndpoint ?? false) ? "Copied to clipboard" : (panel.daemon?.endpoint ?? "http://127.0.0.1:8080/v1")
            subtitleColor: (panel.daemon?.copiedEndpoint ?? false) ? Theme.success : supportingContentColor
            clickable: true
            onClicked: panel.daemon?.copyEndpoint()

            DActionButton {
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: Theme.buttonHeightXS
                iconSize: Theme.iconSizeSmall
                iconName: (panel.daemon?.copiedEndpoint ?? false) ? "check" : "content_copy"
                iconColor: (panel.daemon?.copiedEndpoint ?? false) ? Theme.success : Theme.surfaceText
                Accessible.name: "Copy endpoint URL"
                onClicked: panel.daemon?.copyEndpoint()
            }
        }
    }

    // ─── Group 2: Live Telemetry ───
    CcSectionLabel {
        text: "Telemetry"
        visible: (panel.vram?.available ?? false) || panel.isLive
    }

    CcGroup {
        visible: (panel.vram?.available ?? false) || panel.isLive

        CcListRow {
            visible: panel.vram?.available ?? false
            readonly property int pct: panel.vram?.percent ?? 0
            readonly property real used: panel.vram?.used_gib ?? 0
            readonly property real total: panel.vram?.total_gib ?? 0
            readonly property var ram: panel.tel?.ram_gib

            iconName: "memory"
            iconColor: pct >= 97 ? Theme.warning : contentColor
            title: "GPU VRAM"
            subtitle: {
                let s = used.toFixed(1) + " / " + total.toFixed(1) + " GiB";
                if (ram !== null && ram !== undefined)
                    s += " · Host RAM " + ram.toFixed(1) + " GiB";
                return s;
            }
            trailingBadge: pct + "%"
            trailingBadgeColor: pct >= 97 ? Theme.warning : supportingContentColor

            body: Rectangle {
                width: parent.width
                height: 4
                radius: 2
                color: Theme.chipSurface

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (panel.vram?.percent ?? 0) / 100))
                    height: parent.height
                    radius: parent.radius
                    color: (panel.vram?.percent ?? 0) >= 97 ? Theme.warning : Theme.primary

                    Behavior on width {
                        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                }
            }
        }

        CcListRow {
            visible: panel.isLive
            title: panel.isWorking ? (panel.state === "prefilling" ? "Prefilling" : "Generating") : "Inference"
            subtitle: panel.inferenceSummary
            trailingBadge: panel.inferenceBadge
            trailingBadgeColor: panel.isWorking ? Theme.primary : supportingContentColor

            leading: CcStatusDot {
                color: panel.isWorking ? Theme.primary : Theme.success
            }
        }
    }

    // ─── Group 3: Auto-Discovered GGUF Models ───
    CcSectionLabel {
        text: "Models"
        visible: panel.models.length > 0
    }

    CcGroup {
        visible: panel.models.length > 0

        Repeater {
            model: panel.models

            CcListRow {
                id: modelRow
                required property var modelData

                readonly property bool isSelected: modelData.id === (panel.daemon?.selectedModelId ?? "")
                readonly property bool isThisRunning: panel.isRunningOrLoading && modelData.id === (panel.daemon?.runningModelId ?? "")

                active: isSelected
                title: modelData.quant ? (modelData.name + " · " + modelData.quant) : modelData.name
                subtitle: {
                    const sizeStr = (modelData.disk_gib !== null && modelData.disk_gib !== undefined) ? (modelData.disk_gib.toFixed(1) + " GiB") : "";
                    const caps = (modelData.capabilities || []).slice(0, 3).map(c => panel.capLabel(c)).join(" · ");
                    return [modelData.architecture, sizeStr, caps].filter(s => s && s.length > 0).join(" · ");
                }
                trailingBadge: {
                    if (!modelData.available)
                        return "Missing";
                    if (isThisRunning)
                        return panel.state === "loading" ? "Loading" : (panel.state === "switching" ? "Switching" : "Live");
                    return "";
                }
                trailingBadgeColor: !modelData.available ? Theme.error : Theme.primary
                clickable: true
                onClicked: {
                    if (!modelRow.isSelected)
                        panel.daemon?.selectModel(modelData.id);
                }

                leading: CcStatusDot {
                    color: {
                        if (!modelRow.modelData.available)
                            return Theme.error;
                        if (modelRow.isThisRunning)
                            return panel.isWorking ? Theme.primary : Theme.success;
                        if (modelRow.isSelected)
                            return Theme.primary;
                        return Theme.surfaceVariantText;
                    }
                }
            }
        }
    }

    // ─── Group 4: Preferences & Live Logs ───
    CcSectionLabel {
        text: "Preferences & Logs"
    }

    CcGroup {
        CcListRow {
            iconName: (panel.daemon?.toastMode ?? "all") === "off" ? "notifications_off" : "notifications"
            title: "Toast notifications"
            subtitle: "Alerts on ready, stopped, or failure"

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: ["All", "Errors only", "Off"]
                optionValues: ["all", "errors", "off"]
                currentValue: panel.daemon?.toastMode ?? "all"
                onValueChanged: value => {
                    if (value && value !== (panel.daemon?.toastMode ?? "all")) {
                        panel.daemon?.setToastMode(String(value));
                    }
                }
            }
        }

        CcListRow {
            visible: panel.logs.length > 0 || panel.state === "failed"
            iconName: "terminal"
            title: "Server logs"
            subtitle: (!panel.logsExpanded && panel.logs.length > 0)
                ? panel.logs[panel.logs.length - 1]
                : (panel.logs.length + " recent lines")
            showChevron: true
            clickable: true
            onClicked: panel.logsExpanded = !panel.logsExpanded

            DActionButton {
                visible: panel.logsExpanded && panel.logs.length > 0
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: Theme.buttonHeightXS
                iconSize: Theme.iconSizeSmall
                iconName: (panel.daemon?.copiedLogs ?? false) ? "check" : "content_copy"
                iconColor: (panel.daemon?.copiedLogs ?? false) ? Theme.success : Theme.surfaceText
                Accessible.name: "Copy logs"
                onClicked: panel.daemon?.copyLogs()
            }

            body: StyledText {
                width: parent.width
                visible: panel.logsExpanded
                text: panel.logs.length > 0 ? panel.logs.join("\n") : "No logs available."
                font.pixelSize: Theme.fontSizeXSmall
                font.family: Theme.monoFontFamily
                color: Theme.surfaceVariantText
                wrapMode: Text.WrapAnywhere
            }
        }
    }
}
