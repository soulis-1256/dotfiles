import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root

    property var popoutService: null

    // Core reactive state hydrated from `local-llm-ctl status`
    property var statusData: ({})
    property string serverState: "off"
    property string stage: "Stopped"
    property string errorText: ""
    property bool managed: false
    property bool external: false
    property bool configDirty: false
    property string endpoint: "http://127.0.0.1:8080/v1"
    property string baseUrl: "http://127.0.0.1:8080"
    property int port: 8080
    property int uptimeSec: 0

    property string selectedModelId: ""
    property int selectedCtx: 0
    property string selectedCtxShort: ""
    property string selectedKvQuant: "q8_0"
    property bool selectedUseLora: false
    property string selectedLoraPath: ""
    property bool selectedUseSpec: false
    property string selectedEngramPath: ""
    property string selectedProfile: "strict"

    property string defaultProfile: "strict"
    property var globalProfiles: []

    property string runningModelId: ""
    property string runningName: "Local LLM"
    property string runningShortName: "LLM"
    property string runningQuant: ""
    property string runningAlias: ""
    property int runningCtx: 0
    property string runningCtxShort: ""
    property string runningKvQuant: ""
    property bool runningUseLora: false
    property string runningLoraPath: ""
    property string runningProfile: ""

    property var telemetry: ({})
    property var recentLogs: []
    property var models: []

    property bool actionBusy: false
    property int transitionElapsedSec: 0
    property int activeConsoleCount: 0
    property bool copiedEndpoint: false
    property bool copiedLogs: false

    // Persisted toast preference: "all" | "errors" | "off"
    readonly property string toastMode: {
        const raw = pluginData?.toastMode;
        if (raw === "errors" || raw === "off" || raw === "all")
            return raw;
        return "all";
    }

    readonly property bool isTransitioning: serverState === "loading" || serverState === "stopping" || serverState === "switching"
    readonly property bool isWorking: serverState === "prefilling" || serverState === "generating"
    readonly property bool isLive: serverState === "ready" || isWorking
    readonly property bool isRunningOrLoading: isLive || serverState === "loading" || serverState === "switching"
    readonly property bool ccVisible: PopoutService.controlCenterPopout?.shouldBeVisible ?? false

    property bool _hydrated: false
    property double _transitionStartMs: 0
    property double _suppressPollUntilMs: 0
    property var _queuedAction: null
    property int _prevGenTokens: -1
    property double _prevGenMs: 0
    property real fallbackDecodeTps: 0

    readonly property real effectiveDecodeTps: (telemetry?.live_decode_tps > 0) ? telemetry.live_decode_tps : fallbackDecodeTps

    readonly property var selectedModelObj: {
        for (let i = 0; i < models.length; i++) {
            if (models[i].id === selectedModelId)
                return models[i];
        }
        return models.length > 0 ? models[0] : null;
    }

    Component.onCompleted: {
        Qt.callLater(refreshNow);
    }

    function registerConsole(open) {
        activeConsoleCount = Math.max(0, activeConsoleCount + (open ? 1 : -1));
        if (open)
            refreshNow();
    }

    function setToastMode(mode) {
        if (mode !== "all" && mode !== "errors" && mode !== "off")
            return;
        if (pluginService) {
            pluginService.savePluginData("localLlm", "toastMode", mode);
        } else {
            SettingsData.setPluginSetting("localLlm", "toastMode", mode);
            PluginService.pluginDataChanged("localLlm");
        }
    }

    function copyEndpoint() {
        if (!endpoint)
            return;
        Quickshell.execDetached(["dms", "cl", "copy", endpoint]);
        copiedEndpoint = true;
        copyResetTimer.restart();
    }

    function copyLogs() {
        if (!recentLogs || recentLogs.length === 0)
            return;
        Quickshell.execDetached(["dms", "cl", "copy", recentLogs.join("\n")]);
        copiedLogs = true;
        copyLogsResetTimer.restart();
    }

    function formatTokens(n) {
        if (!n || n <= 0)
            return "0";
        if (n >= 1000000)
            return (n / 1000000).toFixed(1) + "M";
        if (n >= 10000)
            return Math.round(n / 1000) + "k";
        if (n >= 1000)
            return (n / 1000).toFixed(1) + "k";
        return String(n);
    }

    function formatCtx(ctx) {
        if (!ctx || ctx <= 0)
            return "";
        if (ctx >= 1024 && (ctx % 1024) === 0)
            return Math.round(ctx / 1024) + "K";
        if (ctx >= 1000)
            return (ctx / 1024).toFixed(1) + "K";
        return String(ctx);
    }

    function kvBytesPerElem(kvQuant) {
        if (kvQuant === "f16")
            return 2.0;
        if (kvQuant === "q4_0")
            return 18.0 / 32.0;
        return 34.0 / 32.0;
    }

    function estimateKvGib(kvArch, ctx, kvQuant) {
        if (!kvArch || !ctx)
            return 0;
        const b = kvBytesPerElem(kvQuant);
        const elems = (ctx * (kvArch.kv_elems_per_tok || 0)) + (kvArch.swa_fixed_elems || 0);
        return (elems * b) / 1073741824.0;
    }

    function estimateKvKibPerTok(kvArch, kvQuant) {
        if (!kvArch)
            return 0;
        return ((kvArch.kv_elems_per_tok || 0) * kvBytesPerElem(kvQuant)) / 1024.0;
    }

    function formatUptime(sec) {
        if (!sec || sec <= 0)
            return "";
        if (sec < 60)
            return sec + "s";
        const mins = Math.floor(sec / 60);
        if (mins < 60)
            return mins + "m";
        const hrs = Math.floor(mins / 60);
        const remM = mins % 60;
        if (hrs < 24)
            return remM > 0 ? (hrs + "h " + remM + "m") : (hrs + "h");
        const days = Math.floor(hrs / 24);
        return days + "d " + (hrs % 24) + "h";
    }

    function _beginTransition(nextState, nextStage) {
        serverState = nextState;
        if (nextStage)
            stage = nextStage;
        _transitionStartMs = Date.now();
        transitionElapsedSec = 0;
        _suppressPollUntilMs = Date.now() + 250;
        pollTimer.restart();
    }

    function _runAction(cmdArgs, optimisticState, optimisticStage) {
        if (actionProc.running) {
            _queuedAction = {
                cmdArgs: cmdArgs,
                optimisticState: optimisticState || "",
                optimisticStage: optimisticStage || ""
            };
            return;
        }
        actionBusy = true;
        if (optimisticState) {
            _beginTransition(optimisticState, optimisticStage || "");
        }
        actionProc.command = ["local-llm-ctl"].concat(cmdArgs);
        actionProc.running = true;
    }

    function toggle() {
        if (serverState === "off" || serverState === "failed" || serverState === "stopping") {
            start();
        } else {
            stop();
        }
    }

    function start(modelId) {
        const args = ["start"];
        if (modelId)
            args.push(modelId);
        const target = modelId ? models.find(m => m.id === modelId) : selectedModelObj;
        const label = target ? target.short_name : runningShortName;
        if (isRunningOrLoading) {
            _runAction(args, "switching", "Switching to " + label + "…");
        } else {
            _runAction(args, "loading", "Starting " + label + "…");
        }
    }

    function stop() {
        _runAction(["stop"], "stopping", "Releasing VRAM…");
    }

    function restart() {
        _runAction(["restart"], "switching", "Restarting " + runningShortName + "…");
    }

    function switchModel(modelId) {
        if (!modelId)
            return;
        const target = models.find(m => m.id === modelId);
        const label = target ? target.short_name : modelId;
        _runAction(["switch", modelId], "switching", "Switching to " + label + "…");
    }

    function selectModel(modelId) {
        if (!modelId)
            return;
        _runAction(["select", modelId], "", "");
    }

    function setCtx(modelId, ctx) {
        if (!modelId || !ctx)
            return;
        _runAction(["select", modelId, "--ctx", String(ctx)], "", "");
    }

    function setKvQuant(modelId, kvQuant) {
        if (!modelId || !kvQuant)
            return;
        _runAction(["select", modelId, "--kv", kvQuant], "", "");
    }

    function setUseLora(modelId, enabled) {
        if (!modelId)
            return;
        _runAction(["select", modelId, "--lora", enabled ? "on" : "off"], "", "");
    }

    function setLora(modelId, loraPath) {
        if (!modelId)
            return;
        _runAction(["select", modelId, "--lora", loraPath || "off"], "", "");
    }

    function setUseSpec(modelId, enabled) {
        if (!modelId)
            return;
        _runAction(["select", modelId, "--spec", enabled ? "on" : "off"], "", "");
    }

    function setParam(modelId, flag, value) {
        if (!modelId || !flag)
            return;
        _runAction(["select", modelId, flag, String(value)], "", "");
    }

    function setSpecNMax(modelId, nMax) {
        if (!modelId || !nMax)
            return;
        _runAction(["select", modelId, "--spec-n-max", String(nMax)], "", "");
    }

    function setSpecSampling(modelId, mode) {
        if (!modelId || !mode)
            return;
        _runAction(["select", modelId, "--spec-sampling", String(mode)], "", "");
    }

    function resetTuning(modelId) {
        if (!modelId)
            return;
        _runAction(["select", modelId, "--reset-tuning"], "", "");
    }

    function setEngram(modelId, engramPath) {
        if (!modelId)
            return;
        _runAction(["select", modelId, "--engram", engramPath || "bundled"], "", "");
    }

    function setProfile(modelId, profileId) {
        if (!modelId || !profileId)
            return;
        _runAction(["select", modelId, "--profile", profileId], "", "");
    }

    function setDefaultProfile(profileId) {
        if (!profileId)
            return;
        _runAction(["default-profile", profileId], "", "");
    }

    function refreshNow() {
        if (statusProc.running)
            return;
        statusProc.running = true;
    }

    function _maybeEmitToast(prevState, nextState, data) {
        if (!_hydrated || toastMode === "off" || prevState === nextState)
            return;

        const r = data.running || {};
        const name = r.name || "Local LLM";
        const quant = r.quant || "";
        const ctxStr = r.ctx_short || "";
        const vram = data.telemetry?.vram;
        const vramStr = (vram && vram.available && vram.used_gib !== null) ? (vram.used_gib.toFixed(1) + " GiB VRAM") : "";

        if (nextState === "failed") {
            ToastService.showError(
                name + " failed to start",
                data.error || "Check Local LLM logs for details",
                "",
                "local-llm"
            );
            return;
        }

        if (toastMode !== "all")
            return;

        if (nextState === "ready" && (prevState === "loading" || prevState === "switching" || prevState === "off")) {
            const parts = [quant, ctxStr, vramStr].filter(s => s && s.length > 0);
            ToastService.showInfo(name + " ready", parts.join(" · "), "", "local-llm");
        } else if (nextState === "off" && prevState === "stopping") {
            ToastService.showInfo("Local LLM stopped", "GPU VRAM released", "", "local-llm");
        }
    }

    function _applyStatus(data) {
        const prevState = serverState;
        const nextState = data.state || "off";

        if (Date.now() < _suppressPollUntilMs && actionBusy)
            return;

        const enteringTransition = (nextState === "loading" || nextState === "stopping" || nextState === "switching");
        const wasTransition = (prevState === "loading" || prevState === "stopping" || prevState === "switching");
        if (enteringTransition && (!wasTransition || prevState !== nextState)) {
            if (_transitionStartMs === 0 || !wasTransition) {
                _transitionStartMs = Date.now();
                transitionElapsedSec = 0;
            }
        } else if (!enteringTransition) {
            _transitionStartMs = 0;
            transitionElapsedSec = 0;
        }

        statusData = data;
        serverState = nextState;
        stage = data.stage || "";
        errorText = data.error || "";
        managed = !!data.managed;
        external = !!data.external;
        configDirty = !!data.config_dirty;
        endpoint = data.endpoint || "http://127.0.0.1:8080/v1";
        baseUrl = data.base_url || "http://127.0.0.1:8080";
        port = data.port || 8080;
        uptimeSec = data.uptime_sec || 0;

        defaultProfile = data.default_profile || "strict";
        globalProfiles = data.global_profiles || [];

        const sel = data.selected || {};
        selectedModelId = sel.model_id || "";
        selectedCtx = sel.ctx || 0;
        selectedCtxShort = sel.ctx_short || "";
        selectedKvQuant = sel.kv_quant || "q8_0";
        selectedUseLora = !!sel.use_lora;
        selectedLoraPath = sel.lora_path || "";
        selectedUseSpec = !!sel.use_spec;
        selectedEngramPath = sel.engram_path || "";
        selectedProfile = sel.profile || defaultProfile;

        const run = data.running || {};
        runningModelId = run.model_id || "";
        runningName = run.name || "Local LLM";
        runningShortName = run.short_name || "LLM";
        runningQuant = run.quant || "";
        runningAlias = run.alias || "";
        runningCtx = run.ctx || 0;
        runningCtxShort = run.ctx_short || "";
        runningKvQuant = run.kv_quant || "";
        runningUseLora = !!run.use_lora;
        runningLoraPath = run.lora_path || "";
        runningProfile = run.profile || "";

        telemetry = data.telemetry || ({});
        recentLogs = data.recent_logs || [];
        models = data.models || [];

        const liveTps = telemetry?.live_decode_tps ?? 0;
        const genTok = telemetry?.live_gen_tokens ?? 0;
        if (nextState === "generating") {
            const nowMs = Date.now();
            if (liveTps > 0) {
                fallbackDecodeTps = liveTps;
                _prevGenTokens = genTok;
                _prevGenMs = nowMs;
            } else if (genTok > 0) {
                if (_prevGenTokens < 0 || genTok < _prevGenTokens) {
                    _prevGenTokens = genTok;
                    _prevGenMs = nowMs;
                    fallbackDecodeTps = 0;
                    fastTpsTimer.restart();
                } else if (genTok > _prevGenTokens && _prevGenMs > 0) {
                    const dt = (nowMs - _prevGenMs) / 1000.0;
                    if (dt >= 0.18) {
                        const inst = (genTok - _prevGenTokens) / dt;
                        fallbackDecodeTps = fallbackDecodeTps > 0 ? (fallbackDecodeTps * 0.4 + inst * 0.6) : inst;
                        _prevGenTokens = genTok;
                        _prevGenMs = nowMs;
                    }
                }
            }
        } else {
            fastTpsTimer.stop();
            _prevGenTokens = -1;
            _prevGenMs = 0;
            fallbackDecodeTps = 0;
        }

        _maybeEmitToast(prevState, nextState, data);
        _hydrated = true;
    }

    Timer {
        id: fastTpsTimer
        interval: 280
        repeat: false
        onTriggered: {
            if (root.serverState === "generating")
                root.refreshNow();
        }
    }

    Timer {
        id: pollTimer
        interval: {
            if (root.isTransitioning || root.isWorking)
                return 450;
            if (root.activeConsoleCount > 0 || root.ccVisible)
                return 550;
            if (root.serverState === "ready")
                return 1000;
            return 5000;
        }
        repeat: true
        running: true
        onTriggered: root.refreshNow()
    }

    Timer {
        id: elapsedTimer
        interval: 1000
        repeat: true
        running: root.isTransitioning
        onTriggered: {
            if (root._transitionStartMs > 0) {
                root.transitionElapsedSec = Math.max(0, Math.floor((Date.now() - root._transitionStartMs) / 1000));
            } else {
                root.transitionElapsedSec += 1;
            }
        }
    }

    Timer {
        id: copyResetTimer
        interval: 1600
        repeat: false
        onTriggered: root.copiedEndpoint = false
    }

    Timer {
        id: copyLogsResetTimer
        interval: 1600
        repeat: false
        onTriggered: root.copiedLogs = false
    }

    Process {
        id: statusProc
        command: ["local-llm-ctl", "status"]
        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw || raw[0] !== "{")
                    return;
                try {
                    const data = JSON.parse(raw);
                    root._applyStatus(data);
                } catch (e) {
                    // Ignore transient parse failures
                }
            }
        }
    }

    Process {
        id: actionProc
        command: ["local-llm-ctl", "toggle"]
        running: false

        stderr: StdioCollector {
            onStreamFinished: {
                const err = text.trim();
                if (err && root.toastMode !== "off") {
                    ToastService.showError("Local LLM", err, "", "local-llm");
                }
            }
        }

        onExited: {
            if (root._queuedAction) {
                const next = root._queuedAction;
                root._queuedAction = null;
                root._runAction(next.cmdArgs, next.optimisticState, next.optimisticStage);
                return;
            }
            root.actionBusy = false;
            root._suppressPollUntilMs = 0;
            Qt.callLater(root.refreshNow);
        }
    }

    IpcHandler {
        target: "localLlm"

        function toggle(): string {
            root.toggle();
            return root.serverState;
        }

        function start(): string {
            root.start();
            return "starting";
        }

        function stop(): string {
            root.stop();
            return "stopping";
        }

        function status(): string {
            return JSON.stringify({
                state: root.serverState,
                model: root.runningName,
                quant: root.runningQuant,
                ctx: root.runningCtxShort || root.selectedCtxShort,
                profile: root.runningProfile || root.selectedProfile,
                endpoint: root.endpoint
            });
        }
    }
}
