import QtQuick

Item {
    id: root

    property int code: 0
    property bool isDay: true
    property real size: 24
    property color color: "#f2f2f2"
    property bool animated: true

    implicitWidth: size
    implicitHeight: size

    readonly property real u: size / 24
    readonly property real dpr: {
        const win = Window.window;
        if (win && win.screen)
            return win.screen.devicePixelRatio;
        return Screen.devicePixelRatio || 1;
    }
    readonly property string kind: classify(code, isDay)
    readonly property bool motion: animated && visible && opacity > 0.01 && (!Window.window || Window.window.visible)
    readonly property bool needsTick: motion && (showSun || showMoon || dropCount > 0 || showFog || showBolt)

    onKindChanged: {
        if (sunCanvas && sunCanvas.visible) sunCanvas.requestPaint();
        if (moonCanvas && moonCanvas.visible) moonCanvas.requestPaint();
        if (rearCloudCanvas && rearCloudCanvas.visible) rearCloudCanvas.requestPaint();
        if (frontCloudCanvas && frontCloudCanvas.visible) frontCloudCanvas.requestPaint();
        if (boltCanvas && boltCanvas.visible) boltCanvas.requestPaint();
    }

    readonly property bool showSun: kind === "clear-day" || kind === "partly-day"
    readonly property bool showMoon: kind === "clear-night" || kind === "partly-night"
    readonly property bool sunLarge: kind === "clear-day"
    readonly property bool moonLarge: kind === "clear-night"
    readonly property bool showFrontCloud: kind !== "clear-day" && kind !== "clear-night" && kind !== "fog"
    readonly property bool showRearCloud: kind === "cloudy" || kind === "rain" || kind === "light-rain" || kind === "heavy-rain" || snow
    readonly property bool showFog: kind === "fog"
    readonly property bool showBolt: kind === "thunder" || kind === "thunder-hail"
    readonly property bool snow: kind === "light-snow" || kind === "snow" || kind === "heavy-snow"
    readonly property bool hail: kind === "thunder-hail"

    readonly property int dropCount: {
        switch (kind) {
        case "drizzle":
            return 2;
        case "light-rain":
            return 3;
        case "rain":
            return 5;
        case "heavy-rain":
            return 6;
        case "light-snow":
            return 3;
        case "snow":
            return 4;
        case "heavy-snow":
            return 6;
        case "thunder":
        case "thunder-hail":
            return 2;
        default:
            return 0;
        }
    }

    readonly property int fallMs: {
        switch (kind) {
        case "drizzle":
            return 1400;
        case "light-rain":
            return 1150;
        case "rain":
            return 950;
        case "heavy-rain":
            return 720;
        case "light-snow":
            return 2600;
        case "snow":
            return 2200;
        case "heavy-snow":
            return 1600;
        case "thunder":
        case "thunder-hail":
            return 1200;
        default:
            return 1000;
        }
    }

    function classify(cCode, day) {
        const c = Number(cCode);
        if (c === 0 || c === 1)
            return day ? "clear-day" : "clear-night";
        if (c === 2)
            return day ? "partly-day" : "partly-night";
        if (c === 45 || c === 48)
            return "fog";
        if (c === 51 || c === 53 || c === 55 || c === 56 || c === 57)
            return "drizzle";
        if (c === 61 || c === 66 || c === 80)
            return "light-rain";
        if (c === 63 || c === 81)
            return "rain";
        if (c === 65 || c === 67 || c === 82)
            return "heavy-rain";
        if (c === 71 || c === 77 || c === 85)
            return "light-snow";
        if (c === 73)
            return "snow";
        if (c === 75 || c === 86)
            return "heavy-snow";
        if (c === 95)
            return "thunder";
        if (c === 96 || c === 99)
            return "thunder-hail";
        return "cloudy";
    }

    property real phaseOffset: 0
    property real floatPhase: 0
    property real fogPhase: 0
    property real precipPhase: 0
    property real boltFlash: 0.85
    property real _boltMs: 0
    property double _lastTickMs: 0

    readonly property real floatOffset: motion ? Math.sin(floatPhase + phaseOffset) * (0.25 * u) : 0

    Timer {
        id: animTimer
        // ~12 FPS for precipitation/lightning, ~8 FPS for gentle sun/moon/fog drift
        // instead of VSync-locked 180Hz/165Hz NumberAnimations that wake both bars every frame.
        interval: (root.dropCount > 0 || root.showBolt) ? 84 : 125
        repeat: true
        running: root.needsTick

        onRunningChanged: {
            if (running) {
                root._lastTickMs = Date.now();
            } else {
                root.boltFlash = 0.85;
            }
        }

        onTriggered: {
            const now = Date.now();
            const dt = Math.min(250, Math.max(1, now - (root._lastTickMs || now)));
            root._lastTickMs = now;

            if (root.showSun || root.showMoon) {
                root.floatPhase = (root.floatPhase + (dt / 4200) * Math.PI * 2) % (Math.PI * 2);
            }
            if (root.showFog) {
                root.fogPhase = (root.fogPhase + (dt / 4800) * Math.PI * 2) % (Math.PI * 2);
            }
            if (root.dropCount > 0) {
                root.precipPhase = (root.precipPhase + dt / Math.max(1, root.fallMs)) % 1.0;
            }
            if (root.showBolt) {
                const t = (root._boltMs + dt) % 4280;
                root._boltMs = t;
                let flash = 0.85;
                if (t >= 3800 && t < 3860) {
                    flash = 0.85 + 0.15 * ((t - 3800) / 60);
                } else if (t >= 3860 && t < 3910) {
                    flash = 1.0;
                } else if (t >= 3910 && t < 3960) {
                    flash = 1.0 - 0.45 * ((t - 3910) / 50);
                } else if (t >= 3960 && t < 4030) {
                    flash = 0.55 + 0.45 * ((t - 3960) / 70);
                } else if (t >= 4030) {
                    flash = 1.0 - 0.15 * ((t - 4030) / 250);
                }
                if (flash !== root.boltFlash) {
                    root.boltFlash = flash;
                }
            }
        }
    }

    // =========================================================================
    // 1. SUN SPHERE (warm golden-orange diagonal sphere)
    // =========================================================================
    Canvas {
        id: sunCanvas
        visible: root.showSun
        width: (root.sunLarge ? 18.5 : 17.5) * root.u
        height: width
        x: (root.sunLarge ? 2.75 : 1.2) * root.u
        y: ((root.sunLarge ? 2.75 : 1.4) * root.u) + root.floatOffset
        renderStrategy: Canvas.Immediate
        antialiasing: true

        property real paintScale: root.dpr
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

        onVisibleChanged: if (visible) requestPaint()
        onPaintScaleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Component.onCompleted: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
            ctx.clearRect(0, 0, width, height);

            const cx = width / 2;
            const cy = height / 2;
            const r = width / 2;

            const grad = ctx.createLinearGradient(cx - r * 0.7, cy - r * 0.7, cx + r * 0.7, cy + r * 0.7);
            grad.addColorStop(0.0, "#ffcf00");
            grad.addColorStop(0.5, "#ff9d00");
            grad.addColorStop(1.0, "#ff6a00");

            ctx.fillStyle = grad;
            ctx.beginPath();
            ctx.arc(cx, cy, r - 0.5, 0, Math.PI * 2);
            ctx.fill();
        }
    }

    // =========================================================================
    // 2. MOON CRESCENT (rounded golden crescent)
    // =========================================================================
    Canvas {
        id: moonCanvas
        visible: root.showMoon
        width: (root.moonLarge ? 17.5 : 15.0) * root.u
        height: width
        x: (root.moonLarge ? 3.25 : 2.0) * root.u
        y: ((root.moonLarge ? 3.25 : 1.6) * root.u) + root.floatOffset
        renderStrategy: Canvas.Immediate
        antialiasing: true

        property real paintScale: root.dpr
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

        onVisibleChanged: if (visible) requestPaint()
        onPaintScaleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Component.onCompleted: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
            ctx.clearRect(0, 0, width, height);

            const sx = width / 48;
            const sy = height / 48;

            const grad = ctx.createLinearGradient(12 * sx, 6 * sy, 40 * sx, 42 * sy);
            grad.addColorStop(0.0, "#fffde7");
            grad.addColorStop(0.35, "#ffd54f");
            grad.addColorStop(0.75, "#ffb300");
            grad.addColorStop(1.0, "#ff8f00");

            ctx.fillStyle = grad;
            ctx.beginPath();
            ctx.moveTo(37.9026 * sx, 33.0093 * sy);
            ctx.bezierCurveTo(32.9320 * sx, 41.6185 * sy, 21.9234 * sx, 44.5683 * sy, 13.3141 * sx, 39.5977 * sy);
            ctx.bezierCurveTo(10.9696 * sx, 38.2441 * sy, 8.99587 * sx, 36.4129 * sy, 7.49260 * sx, 34.2300 * sy);
            ctx.bezierCurveTo(6.99000 * sx, 33.5001 * sy, 7.31511 * sx, 32.4922 * sy, 8.14944 * sx, 32.1936 * sy);
            ctx.bezierCurveTo(14.9298 * sx, 29.7668 * sy, 18.5612 * sx, 26.9546 * sy, 20.6685 * sx, 22.9320 * sy);
            ctx.bezierCurveTo(22.8870 * sx, 18.6973 * sy, 23.4603 * sx, 14.0586 * sy, 21.9083 * sx, 7.70019 * sy);
            ctx.bezierCurveTo(21.6937 * sx, 6.82096 * sy, 22.3882 * sx, 5.98380 * sy, 23.2920 * sx, 6.03228 * sy);
            ctx.bezierCurveTo(26.0941 * sx, 6.18262 * sy, 28.8316 * sx, 6.98753 * sy, 31.3141 * sx, 8.42082 * sy);
            ctx.bezierCurveTo(39.9234 * sx, 13.3914 * sy, 42.8731 * sx, 24.4000 * sy, 37.9026 * sx, 33.0093 * sy);
            ctx.closePath();
            ctx.fill();
        }
    }

    // =========================================================================
    // 3. REAR CLOUD (Atmospheric Sky Blue / Moody Rain Layer)
    // =========================================================================
    Canvas {
        id: rearCloudCanvas
        visible: root.showRearCloud
        width: 14.5 * root.u
        height: 10.2 * root.u
        x: 8.2 * root.u
        y: (root.dropCount > 0 ? 2.6 : 4.0) * root.u
        renderStrategy: Canvas.Immediate
        antialiasing: true

        property real paintScale: root.dpr
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

        onVisibleChanged: if (visible) requestPaint()
        onPaintScaleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Component.onCompleted: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
            ctx.clearRect(0, 0, width, height);

            const w = width;
            const h = height;

            const isRain = root.kind === "rain" || root.kind === "light-rain" || root.kind === "heavy-rain" || root.kind === "drizzle";
            const rearGrad = ctx.createLinearGradient(0, 0, 0, h);
            if (isRain) {
                rearGrad.addColorStop(0.0, "#94a3b8");
                rearGrad.addColorStop(1.0, "#475569");
            } else {
                rearGrad.addColorStop(0.0, "#c8e2fb");
                rearGrad.addColorStop(1.0, "#82baf6");
            }
            ctx.fillStyle = rearGrad;

            const rPill = h * 0.24;
            const pillY = h - rPill * 2;

            ctx.beginPath();
            ctx.arc(w - rPill, pillY + rPill, rPill, -Math.PI * 0.5, Math.PI * 0.5, false);
            ctx.arc(rPill, pillY + rPill, rPill, Math.PI * 0.5, Math.PI * 1.5, false);
            ctx.closePath();
            ctx.fill();

            ctx.beginPath();
            ctx.arc(w * 0.28, h * 0.54, h * 0.38, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(w * 0.54, h * 0.42, h * 0.46, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(w * 0.76, h * 0.60, h * 0.34, 0, Math.PI * 2);
            ctx.fill();
        }
    }

    // =========================================================================
    // 4. FRONT CLOUD (Pure White / Moody Silver-Slate Rain Cloud)
    // =========================================================================
    Canvas {
        id: frontCloudCanvas
        visible: root.showFrontCloud
        width: (root.showBolt ? 19.6 : (root.kind.indexOf("partly") === 0 ? 15.2 : 16.2)) * root.u
        height: (root.showBolt ? 12.0 : 11.2) * root.u
        x: (root.showBolt ? 2.2 : (root.kind.indexOf("partly") === 0 ? 8.0 : 3.4)) * root.u
        y: (root.showBolt ? 2.2 : (root.kind.indexOf("partly") === 0 ? 9.6 : (root.dropCount > 0 ? 3.6 : 6.6))) * root.u
        renderStrategy: Canvas.Immediate
        antialiasing: true

        property real paintScale: root.dpr
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

        onVisibleChanged: if (visible) requestPaint()
        onPaintScaleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Component.onCompleted: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
            ctx.clearRect(0, 0, width, height);

            const w = width;
            const h = height;

            const isThunder = root.kind === "thunder" || root.kind === "thunder-hail";
            const isRain = root.kind === "rain" || root.kind === "light-rain" || root.kind === "heavy-rain" || root.kind === "drizzle";
            const frontGrad = ctx.createLinearGradient(0, 0, 0, h);
            if (isThunder) {
                frontGrad.addColorStop(0.0, "#eef1f6");
                frontGrad.addColorStop(0.5, "#cbd5e1");
                frontGrad.addColorStop(1.0, "#94a3b8");
            } else if (isRain) {
                frontGrad.addColorStop(0.0, "#e2e8f0");
                frontGrad.addColorStop(0.5, "#94a3b8");
                frontGrad.addColorStop(1.0, "#64748b");
            } else {
                frontGrad.addColorStop(0.0, "#ffffff");
                frontGrad.addColorStop(0.6, "#f8fafc");
                frontGrad.addColorStop(1.0, "#e2e8f0");
            }
            ctx.fillStyle = frontGrad;

            const rPill = h * 0.24;
            const pillY = h - rPill * 2;

            ctx.beginPath();
            ctx.arc(w - rPill, pillY + rPill, rPill, -Math.PI * 0.5, Math.PI * 0.5, false);
            ctx.arc(rPill, pillY + rPill, rPill, Math.PI * 0.5, Math.PI * 1.5, false);
            ctx.closePath();
            ctx.fill();

            ctx.beginPath();
            ctx.arc(w * 0.28, h * 0.54, h * 0.38, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(w * 0.54, h * 0.42, h * 0.46, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(w * 0.76, h * 0.60, h * 0.34, 0, Math.PI * 2);
            ctx.fill();
        }
    }

    // =========================================================================
    // 5. LIGHTNING BOLT (centered golden-orange bolt)
    // =========================================================================
    Canvas {
        id: boltCanvas
        visible: root.showBolt
        opacity: root.boltFlash
        width: 6.8 * root.u
        height: 11.2 * root.u
        x: (24 - 6.8) / 2 * root.u
        y: 9.0 * root.u
        renderStrategy: Canvas.Immediate
        antialiasing: true

        property real paintScale: root.dpr
        canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

        onVisibleChanged: if (visible) requestPaint()
        onPaintScaleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Component.onCompleted: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
            ctx.clearRect(0, 0, width, height);

            const grad = ctx.createLinearGradient(0, 0, width, height);
            grad.addColorStop(0.0, "#ffb300");
            grad.addColorStop(1.0, "#f57c00");
            ctx.fillStyle = grad;

            ctx.beginPath();
            ctx.moveTo(width * 0.45, 0);
            ctx.lineTo(width * 0.05, height * 0.52);
            ctx.lineTo(width * 0.48, height * 0.52);
            ctx.lineTo(width * 0.30, height);
            ctx.lineTo(width * 0.95, height * 0.44);
            ctx.lineTo(width * 0.58, height * 0.44);
            ctx.closePath();
            ctx.fill();
        }
    }

    // =========================================================================
    // 6. PRECIPITATION (Cyan Capsule Rain Pills / Snowballs)
    // =========================================================================
    Repeater {
        model: root.dropCount

        Item {
            id: dropItem
            required property int index

            readonly property bool isSnowflake: root.snow || (root.hail && index % 2 === 1)
            readonly property bool isStorm: root.showBolt

            // Signature 24-degree slant (/ orientation)
            readonly property real angleRad: 24 * Math.PI / 180
            readonly property real sinA: Math.sin(angleRad)
            readonly property real cosA: Math.cos(angleRad)

            // Flanked slots for storm (teardrops flanking the bolt)
            readonly property var stormSlotX: [5.6, 15.4]
            readonly property var stormSlotY: [15.6, 14.8]

            // Staggered slots for rain (staggered 2-row layout)
            readonly property var slotX: [6.8, 10.6, 14.4, 8.6, 12.4, 16.2]
            readonly property var slotY: [15.0, 15.0, 15.0, 17.6, 17.6, 17.6]

            readonly property real baseX: (isStorm ? stormSlotX[index % 2] : slotX[index % slotX.length]) * root.u
            readonly property real baseY: (isStorm ? stormSlotY[index % 2] : slotY[index % slotY.length]) * root.u
            readonly property real fallDist: (isStorm ? 1.8 : (dropItem.isSnowflake ? 3.6 : 2.8)) * root.u

            readonly property real progress: root.motion ? (((root.precipPhase - index * 0.25) % 1.0) + 1.0) % 1.0 : (0.2 + (index * 0.16) % 0.65)
            readonly property real sway: isSnowflake ? Math.sin(progress * Math.PI * 2 + index) * 1.4 * root.u : 0

            // Slide smoothly down-and-to-the-left along the 24-degree slant vector
            x: ((baseX + sway) - (progress * fallDist * sinA))
            y: baseY + (progress * fallDist * cosA)
            width: isStorm ? (3.4 * root.u) : (isSnowflake ? 2.4 * root.u : 1.8 * root.u)
            height: isStorm ? (3.4 * root.u) : (isSnowflake ? 2.4 * root.u : (root.kind === "heavy-rain" ? 5.2 : 4.4) * root.u)

            opacity: root.motion ? (0.3 + 0.7 * Math.sin(progress * Math.PI)) : 0.95

            // Storm: teardrop flanking the bolt
            Canvas {
                id: stormTeardropCanvas
                visible: dropItem.isStorm
                anchors.fill: parent
                renderStrategy: Canvas.Immediate
                antialiasing: true

                property real paintScale: root.dpr
                canvasSize: Qt.size(Math.max(1, Math.ceil(width * paintScale)), Math.max(1, Math.ceil(height * paintScale)))

                onVisibleChanged: if (visible) requestPaint()
                onPaintScaleChanged: if (visible) requestPaint()
                onWidthChanged: if (visible) requestPaint()
                onHeightChanged: if (visible) requestPaint()
                Component.onCompleted: if (visible) requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.setTransform(paintScale, 0, 0, paintScale, 0, 0);
                    ctx.clearRect(0, 0, width, height);
                    const w = width;
                    const h = height;
                    ctx.fillStyle = "#00c2ff";
                    ctx.beginPath();
                    ctx.moveTo(w * 0.96, h * 0.04);
                    ctx.bezierCurveTo(w * 0.30, h * 0.25, 0, h * 0.50, w * 0.15, h * 0.85);
                    ctx.bezierCurveTo(w * 0.25, h * 1.0, w * 0.55, h * 0.98, w * 0.75, h * 0.80);
                    ctx.bezierCurveTo(w * 0.92, h * 0.62, w * 0.92, h * 0.30, w * 0.96, h * 0.04);
                    ctx.closePath();
                    ctx.fill();
                }
            }

            // Normal Rain / Snow / Hail
            Rectangle {
                visible: !dropItem.isStorm
                anchors.centerIn: parent
                width: dropItem.isSnowflake ? (2.4 * root.u) : Math.max(1.8, 1.8 * root.u)
                height: dropItem.isSnowflake ? (2.4 * root.u) : Math.max(3.8, (root.kind === "heavy-rain" ? 5.2 : 4.4) * root.u)
                radius: width / 2
                color: dropItem.isSnowflake ? "#ffffff" : "#00c2ff"
                rotation: dropItem.isSnowflake ? 0 : 24
                antialiasing: true
            }
        }
    }

    // =========================================================================
    // 7. FOG MIST BANDS
    // =========================================================================
    Repeater {
        model: root.showFog ? 3 : 0

        Rectangle {
            required property int index
            readonly property var bandW: [13.0, 18.0, 12.0]
            readonly property var bandY: [8.4, 12.4, 16.4]
            readonly property var bandA: [0.75, 1.0, 0.8]

            height: Math.max(2.4, 2.6 * root.u)
            radius: height / 2
            width: bandW[index] * root.u
            x: ((24 - bandW[index]) / 2) * root.u + (root.motion ? Math.sin(root.fogPhase + index * 1.4) * (1.6 * root.u) : 0)
            y: bandY[index] * root.u
            color: "#cbd5e1"
            opacity: bandA[index]
            antialiasing: true
        }
    }
}
