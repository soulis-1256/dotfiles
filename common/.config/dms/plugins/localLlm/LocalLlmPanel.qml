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
    property bool tuningExpanded: false
    property int localCtxIndex: 0
    property int localTempStep: 20
    property int localTopPStep: 19
    property int localTopK: 40
    property int localMinPStep: 0
    property int localPresStep: 0
    property int localSpecNMax: 2
    property string _syncedTuningSig: ""
    property string _syncedModelId: ""
    property int _syncedCtx: -1
    property int _pendingCtx: -1
    property var engramOptions: []
    property var engramOptionValues: []
    property string _syncedEngramSig: ""
    property var loraOptions: []
    property var loraOptionValues: []
    property string _syncedLoraSig: ""
    property var profileOptions: []
    property var profileOptionValues: []
    property string _syncedProfileSig: ""
    property var defaultProfileOptions: []
    property var defaultProfileOptionValues: []
    property string _syncedDefaultProfileSig: ""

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

    readonly property var modelLoras: selModel?.loras ?? []
    readonly property bool activeUseLora: selModel?.settings?.use_lora ?? false
    readonly property string activeLoraPath: activeUseLora ? (selModel?.settings?.lora_path ?? "") : ""
    readonly property string loraSig: {
        const list = modelLoras;
        if (!list || list.length === 0)
            return "";
        return list.map(l => (l.path || "") + "=" + (l.label || l.name || "")).join("|");
    }
    readonly property var activeLoraObj: {
        const list = modelLoras;
        if (activeLoraPath) {
            for (let i = 0; i < list.length; i++) {
                if ((list[i].path || "") === activeLoraPath)
                    return list[i];
            }
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property var modelProfiles: selModel?.profiles ?? []
    readonly property string activeProfileId: selModel?.settings?.profile ?? selModel?.default_profile ?? "strict"
    readonly property string profileSig: {
        const list = modelProfiles;
        if (!list || list.length === 0)
            return "";
        return list.map(p => (p.id || "") + "=" + (p.label || "")).join("|");
    }
    readonly property var activeProfileObj: {
        const list = modelProfiles;
        for (let i = 0; i < list.length; i++) {
            if ((list[i].id || "") === activeProfileId)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property var globalProfiles: daemon?.globalProfiles ?? []
    readonly property string activeDefaultProfileId: daemon?.defaultProfile ?? "strict"
    readonly property string defaultProfileSig: {
        const list = globalProfiles;
        if (!list || list.length === 0)
            return "";
        return list.map(p => (p.id || "") + "=" + (p.label || "")).join("|");
    }

    readonly property var effParams: selModel?.settings?.effective_params ?? ({})
    readonly property bool tuningModified: selModel?.settings?.tuning_modified ?? false
    readonly property bool specActive: (selModel?.has_spec ?? false) && (selModel?.settings?.use_spec ?? false)
    readonly property int specNMaxLimit: Math.max(1, selModel?.spec_n_max_limit ?? 4)
    readonly property string activeSpecSampling: selModel?.settings?.spec_sampling || selModel?.spec_sampling || "greedy"
    readonly property string tuningSig: {
        const ep = effParams;
        const s = selModel?.settings;
        return [
            selModelId,
            s?.profile ?? "",
            ep?.temp ?? 1.0,
            ep?.top_p ?? 0.95,
            ep?.top_k ?? 40,
            ep?.min_p ?? 0.0,
            ep?.presence_penalty ?? 0.0,
            s?.spec_n_max ?? 2,
            s?.spec_sampling ?? ""
        ].join("|");
    }

    function _syncTuningFromBackend() {
        if (!selModelId || tuningSig === _syncedTuningSig)
            return;
        _syncedTuningSig = tuningSig;
        const ep = effParams;
        if (!tempSlider.isDragging)
            localTempStep = Math.max(0, Math.min(30, Math.round(Number(ep?.temp ?? 1.0) * 20)));
        if (!topPSlider.isDragging)
            localTopPStep = Math.max(2, Math.min(20, Math.round(Number(ep?.top_p ?? 0.95) * 20)));
        if (!topKSlider.isDragging)
            localTopK = Math.max(0, Math.min(100, Math.round(Number(ep?.top_k ?? 40))));
        if (!minPSlider.isDragging)
            localMinPStep = Math.max(0, Math.min(25, Math.round(Number(ep?.min_p ?? 0.0) * 100)));
        if (!presSlider.isDragging)
            localPresStep = Math.max(0, Math.min(20, Math.round(Number(ep?.presence_penalty ?? 0.0) * 10)));
        if (!specNMaxSlider.isDragging)
            localSpecNMax = Math.max(1, Math.min(specNMaxLimit, Math.round(Number(selModel?.settings?.spec_n_max ?? selModel?.spec_n_max ?? 2))));
    }

    function _syncProfileOptions() {
        if (profileSig === _syncedProfileSig)
            return;
        _syncedProfileSig = profileSig;
        const list = modelProfiles;
        profileOptions = list.map(p => p.label || p.id || "");
        profileOptionValues = list.map(p => p.id || "");
    }

    function _syncDefaultProfileOptions() {
        if (defaultProfileSig === _syncedDefaultProfileSig)
            return;
        _syncedDefaultProfileSig = defaultProfileSig;
        const list = globalProfiles;
        defaultProfileOptions = list.map(p => p.label || p.id || "");
        defaultProfileOptionValues = list.map(p => p.id || "");
    }

    function _syncEngramOptions() {
        if (engramSig === _syncedEngramSig)
            return;
        _syncedEngramSig = engramSig;
        const list = modelEngrams;
        engramOptions = list.map(e => e.label || e.quant || "Bundled");
        engramOptionValues = list.map(e => e.path || "bundled");
    }

    function _syncLoraOptions() {
        if (loraSig === _syncedLoraSig)
            return;
        _syncedLoraSig = loraSig;
        const list = modelLoras;
        loraOptions = ["Off"].concat(list.map(l => l.label || l.name || "LoRA"));
        loraOptionValues = ["off"].concat(list.map(l => l.path || ""));
    }

    function formatLoraDesc(loraObj) {
        if (!loraObj)
            return "";
        const name = loraObj.name || "";
        const mib = (loraObj.size_mib !== null && loraObj.size_mib !== undefined)
            ? Number(loraObj.size_mib)
            : ((loraObj.bytes || 0) / 1048576.0);
        if (mib >= 1024)
            return name + " · " + (mib / 1024.0).toFixed(1) + " GiB";
        if (mib > 0)
            return name + " · " + Math.round(mib) + " MiB";
        return name;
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
            let draftStr = "Draft " + Math.round(tel.draft_acceptance) + "%";
            if (tel?.draft_mean_len !== null && tel?.draft_mean_len !== undefined && tel.draft_mean_len > 0) {
                draftStr += " (" + Number(tel.draft_mean_len).toFixed(1) + " tok/step)";
            }
            parts.push(draftStr);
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
        case "dflash2":
            return "DFlash-2";
        case "dflash":
            return "DFlash";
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
        _syncLoraOptions();
        _syncProfileOptions();
        _syncDefaultProfileOptions();
        _syncTuningFromBackend();
    }

    onStateChanged: {
        if (state === "failed")
            logsExpanded = true;
    }

    onSelModelIdChanged: {
        _syncCtxFromBackend();
        _syncTuningFromBackend();
    }
    onBackendCtxChanged: _syncCtxFromBackend()
    onEngramSigChanged: _syncEngramOptions()
    onLoraSigChanged: _syncLoraOptions()
    onProfileSigChanged: _syncProfileOptions()
    onDefaultProfileSigChanged: _syncDefaultProfileOptions()
    onTuningSigChanged: _syncTuningFromBackend()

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

        // Sampling profile selector (per-model, falls back to global default)
        CcListRow {
            visible: panel.selModel !== null && panel.profileOptions.length > 0
            iconName: "style"
            title: "Sampling profile"
            subtitle: panel.activeProfileObj?.summary ?? "Sampling and reasoning behavior"

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: panel.profileOptions
                optionValues: panel.profileOptionValues
                currentValue: panel.activeProfileId
                onValueChanged: value => {
                    if (!value || !panel.selModel)
                        return;
                    const strVal = String(value);
                    if (strVal !== panel.activeProfileId) {
                        panel.daemon?.setProfile(panel.selModel.id, strVal);
                    }
                }
            }
        }

        // Collapsible advanced tuning header (hyperparameters + speculative knobs)
        CcListRow {
            visible: panel.selModel !== null
            iconName: "tune"
            title: "Advanced tuning"
            subtitle: panel.selModel?.settings?.params_summary ?? "Customize sampling and speculative params"
            trailingBadge: panel.tuningModified ? "Modified" : ""
            trailingBadgeColor: Theme.warning
            showChevron: true
            clickable: true
            onClicked: panel.tuningExpanded = !panel.tuningExpanded

            DActionButton {
                visible: panel.tuningModified
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: Theme.buttonHeightXS
                iconSize: Theme.iconSizeSmall
                iconName: "refresh"
                iconColor: Theme.surfaceText
                Accessible.name: "Reset tuning to profile defaults"
                onClicked: {
                    if (panel.selModel)
                        panel.daemon?.resetTuning(panel.selModel.id);
                }
            }
        }

        // Expanded hyperparameter & speculative sliders (non-clickable row so drags never collapse drawer)
        CcListRow {
            visible: panel.tuningExpanded && panel.selModel !== null

            body: Column {
                width: parent.width
                spacing: Theme.spacingS

                // Temperature (0.00 .. 1.50, step 0.05)
                Column {
                    width: parent.width
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            width: parent.width - tempValText.width
                            text: "Temperature"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: tempValText
                            text: (panel.localTempStep * 0.05).toFixed(2)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: tempSlider
                        width: parent.width
                        minimum: 0
                        maximum: 30
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: false
                        onSliderValueChanged: v => { panel.localTempStep = v; }
                        onSliderDragFinished: v => {
                            panel.localTempStep = v;
                            const val = Math.round(v * 5) / 100;
                            if (panel.selModel && Math.abs(val - Number(panel.effParams?.temp ?? 1.0)) > 1e-4)
                                panel.daemon?.setParam(panel.selModel.id, "--temp", val.toFixed(2));
                        }
                        Binding { target: tempSlider; property: "value"; value: panel.localTempStep; when: !tempSlider.isDragging }
                    }
                }

                // Top-P (0.10 .. 1.00, step 0.05)
                Column {
                    width: parent.width
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            width: parent.width - topPValText.width
                            text: "Top-P"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: topPValText
                            text: (panel.localTopPStep * 0.05).toFixed(2)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: topPSlider
                        width: parent.width
                        minimum: 2
                        maximum: 20
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: false
                        onSliderValueChanged: v => { panel.localTopPStep = v; }
                        onSliderDragFinished: v => {
                            panel.localTopPStep = v;
                            const val = Math.round(v * 5) / 100;
                            if (panel.selModel && Math.abs(val - Number(panel.effParams?.top_p ?? 0.95)) > 1e-4)
                                panel.daemon?.setParam(panel.selModel.id, "--top-p", val.toFixed(2));
                        }
                        Binding { target: topPSlider; property: "value"; value: panel.localTopPStep; when: !topPSlider.isDragging }
                    }
                }

                // Top-K (0 .. 100, step 1)
                Column {
                    width: parent.width
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            width: parent.width - topKValText.width
                            text: "Top-K"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: topKValText
                            text: String(panel.localTopK)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: topKSlider
                        width: parent.width
                        minimum: 0
                        maximum: 100
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: false
                        onSliderValueChanged: v => { panel.localTopK = v; }
                        onSliderDragFinished: v => {
                            panel.localTopK = v;
                            if (panel.selModel && v !== Math.round(Number(panel.effParams?.top_k ?? 40)))
                                panel.daemon?.setParam(panel.selModel.id, "--top-k", v);
                        }
                        Binding { target: topKSlider; property: "value"; value: panel.localTopK; when: !topKSlider.isDragging }
                    }
                }

                // Min-P (0.00 .. 0.25, step 0.01)
                Column {
                    width: parent.width
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            width: parent.width - minPValText.width
                            text: "Min-P"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: minPValText
                            text: (panel.localMinPStep * 0.01).toFixed(2)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: minPSlider
                        width: parent.width
                        minimum: 0
                        maximum: 25
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: false
                        onSliderValueChanged: v => { panel.localMinPStep = v; }
                        onSliderDragFinished: v => {
                            panel.localMinPStep = v;
                            const val = Math.round(v) / 100;
                            if (panel.selModel && Math.abs(val - Number(panel.effParams?.min_p ?? 0.0)) > 1e-4)
                                panel.daemon?.setParam(panel.selModel.id, "--min-p", val.toFixed(2));
                        }
                        Binding { target: minPSlider; property: "value"; value: panel.localMinPStep; when: !minPSlider.isDragging }
                    }
                }

                // Presence penalty (0.0 .. 2.0, step 0.1)
                Column {
                    width: parent.width
                    spacing: 2
                    Row {
                        width: parent.width
                        StyledText {
                            width: parent.width - presValText.width
                            text: "Presence penalty"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: presValText
                            text: (panel.localPresStep * 0.1).toFixed(1)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: presSlider
                        width: parent.width
                        minimum: 0
                        maximum: 20
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: false
                        onSliderValueChanged: v => { panel.localPresStep = v; }
                        onSliderDragFinished: v => {
                            panel.localPresStep = v;
                            const val = Math.round(v * 10) / 100;
                            if (panel.selModel && Math.abs(val - Number(panel.effParams?.presence_penalty ?? 0.0)) > 1e-4)
                                panel.daemon?.setParam(panel.selModel.id, "--presence-penalty", val.toFixed(1));
                        }
                        Binding { target: presSlider; property: "value"; value: panel.localPresStep; when: !presSlider.isDragging }
                    }
                }

                // Speculative draft tokens (n-max)
                Column {
                    width: parent.width
                    visible: panel.specActive
                    spacing: 2

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.outlineVariant
                        opacity: 0.4
                    }

                    Row {
                        width: parent.width
                        topPadding: Theme.spacingXXS
                        StyledText {
                            width: parent.width - nMaxValText.width
                            text: "Draft tokens (n-max)"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: nMaxValText
                            text: String(panel.localSpecNMax)
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.primary
                        }
                    }
                    DSlider {
                        id: specNMaxSlider
                        width: parent.width
                        minimum: 1
                        maximum: panel.specNMaxLimit
                        step: 1
                        size: "s"
                        showValue: false
                        showStops: true
                        onSliderValueChanged: v => { panel.localSpecNMax = v; }
                        onSliderDragFinished: v => {
                            panel.localSpecNMax = v;
                            if (panel.selModel && v !== Math.round(Number(panel.selModel?.settings?.spec_n_max ?? panel.selModel?.spec_n_max ?? 2)))
                                panel.daemon?.setSpecNMax(panel.selModel.id, v);
                        }
                        Binding { target: specNMaxSlider; property: "value"; value: panel.localSpecNMax; when: !specNMaxSlider.isDragging }
                    }
                }
            }
        }

        // Expanded speculative draft sampling row
        CcListRow {
            visible: panel.tuningExpanded && panel.specActive
            title: "Draft sampling"
            subtitle: "Greedy (argmax) or probabilistic verification"

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: ["Greedy", "Probabilistic"]
                optionValues: ["greedy", "probabilistic"]
                currentValue: panel.activeSpecSampling
                onValueChanged: value => {
                    if (!value || !panel.selModel)
                        return;
                    const strVal = String(value);
                    if (strVal !== panel.activeSpecSampling)
                        panel.daemon?.setSpecSampling(panel.selModel.id, strVal);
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

        // Optional speculative decoding toggle (DFlash-2 / DFlash / DSpark / Draft / MTP)
        CcToggleRow {
            visible: panel.selModel?.has_spec ?? false
            iconName: "bolt"
            text: ((panel.selModel?.spec_label ?? "") ? (panel.selModel.spec_label + " speculative") : "Speculative decoding")
            description: panel.selModel?.spec_detail ?? ""
            checked: panel.selModel?.settings?.use_spec ?? false
            onToggled: checked => {
                if (panel.selModel)
                    panel.daemon?.setUseSpec(panel.selModel.id, checked);
            }
        }

        // Optional LoRA adapter toggle (single adapter in folder)
        CcToggleRow {
            visible: panel.modelLoras.length === 1
            iconName: "tune"
            text: "LoRA adapter"
            description: panel.formatLoraDesc(panel.modelLoras[0])
            checked: panel.activeUseLora
            onToggled: checked => {
                if (panel.selModel)
                    panel.daemon?.setUseLora(panel.selModel.id, checked);
            }
        }

        // Optional LoRA adapter selector (multiple adapters in folder)
        CcListRow {
            visible: panel.modelLoras.length > 1
            iconName: "tune"
            title: "LoRA adapter"
            subtitle: panel.activeUseLora && panel.activeLoraObj
                ? panel.formatLoraDesc(panel.activeLoraObj)
                : ("Off · " + panel.modelLoras.length + " adapters available")

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: panel.loraOptions
                optionValues: panel.loraOptionValues
                currentValue: panel.activeUseLora && panel.activeLoraPath ? panel.activeLoraPath : "off"
                onValueChanged: value => {
                    if (!value || !panel.selModel)
                        return;
                    const strVal = String(value);
                    const curVal = panel.activeUseLora && panel.activeLoraPath ? panel.activeLoraPath : "off";
                    if (strVal !== curVal) {
                        panel.daemon?.setLora(panel.selModel.id, strVal === "off" ? "" : strVal);
                    }
                }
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
            visible: panel.defaultProfileOptions.length > 0
            iconName: "tune"
            title: "Default profile"
            subtitle: "Starting profile for models without a custom choice"

            DDropdown {
                anchors.verticalCenter: parent.verticalCenter
                compactMode: true
                dropdownWidth: CcMetrics.rowDropdownWidth
                alignPopupRight: true
                options: panel.defaultProfileOptions
                optionValues: panel.defaultProfileOptionValues
                currentValue: panel.activeDefaultProfileId
                onValueChanged: value => {
                    if (!value)
                        return;
                    const strVal = String(value);
                    if (strVal !== panel.activeDefaultProfileId) {
                        panel.daemon?.setDefaultProfile(strVal);
                    }
                }
            }
        }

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
