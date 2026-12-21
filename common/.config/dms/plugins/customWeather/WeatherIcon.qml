import QtQuick
import "Studio.js" as Studio

Canvas {
    id: root

    property int code: 0
    property bool isDay: true
    property real size: 24
    property bool light: false
    property bool animated: true

    implicitWidth: size
    implicitHeight: size
    readonly property string kind: Studio.classify(code, isDay)
    antialiasing: true
    readonly property var layers: ({
        cloud: Qt.resolvedUrl("layers/cloud.png").toString(),
        rain: Qt.resolvedUrl("layers/rain.png").toString(),
        storm: Qt.resolvedUrl("layers/storm.png").toString(),
        fog: Qt.resolvedUrl("layers/fog.png").toString()
    })

    // Clear skies are static. Only animate an icon when its window is visible.
    readonly property bool moving: root.animated && root.visible && root.opacity > 0.01
        && root.Window.window !== null && root.Window.window.visible && !root.kind.startsWith("clear")
    readonly property bool precipitating: !kind.startsWith("partly") && kind !== "cloudy" && kind !== "fog"
    property real elapsedMs: 0

    FrameAnimation {
        running: root.moving && root.precipitating
        onTriggered: {
            root.elapsedMs += Math.min(frameTime, 0.1) * 1000;
            root.requestPaint();
        }
    }

    Timer {
        interval: 66
        repeat: true
        running: root.moving && !root.precipitating
        onTriggered: {
            root.elapsedMs += interval;
            root.requestPaint();
        }
    }

    onKindChanged: {
        elapsedMs = 0;
        requestPaint();
    }
    onLightChanged: requestPaint()
    onSizeChanged: requestPaint()
    onImageLoaded: requestPaint()
    onAvailableChanged: {
        if (available) {
            for (const url of Object.values(layers))
                loadImage(url);
            requestPaint();
        }
    }
    onPaint: {
        if (size <= 0)
            return;
        const ctx = getContext("2d");
        ctx.reset();
        Studio.weatherFrame(ctx, size, kind, elapsedMs, light, layers);
    }
}
