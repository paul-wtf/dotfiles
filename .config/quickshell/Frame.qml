import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.status

// One click-through window draws the frame and its four concave viewport
// corners. No exclusive zones: the gaps set in Theme.qml keep windows clear.
PanelWindow {
    id: frame

    anchors { top: true; left: true; right: true; bottom: true }
    exclusiveZone: -1
    color: "transparent"

    // Leere Input-Region: alle Klicks gehen an die Fenster darunter.
    mask: Region {}

    WlrLayershell.layer: WlrLayer.Top

    readonly property int t: Theme.frameThickness
    readonly property int r: Theme.viewportRadius

    // With a bar, the bar is the top side.
    Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: frame.t; color: Theme.frameBg; visible: Theme.edgeMode }
    Rectangle { anchors { left: parent.left;  top: parent.top; bottom: parent.bottom } width: frame.t;  color: Theme.frameBg }
    Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: frame.t; color: Theme.frameBg }
    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: frame.t; color: Theme.frameBg }

    Loader {
        anchors.fill: parent
        active: Theme.edgeMode
        sourceComponent: StatusLights { suppressed: !frame.visible }
    }

    // ── Konkave Viewport-Ecken ────────────────────────────────────────
    // Zeichnet die Ecke für "oben links"; die anderen drei entstehen durch
    // Rotation. Füllung = Eckquadrat minus Viertelkreis (Radius r).
    component Fillet: Canvas {
        width: frame.r; height: frame.r
        // Eigene Property, weil onPaint allein Theme-Änderungen nicht mitbekommt.
        property color fillColor: Theme.frameBg
        onFillColorChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = String(fillColor)
            ctx.beginPath()
            ctx.moveTo(0, 0)
            ctx.lineTo(width, 0)
            ctx.arc(width, height, width, -Math.PI / 2, Math.PI, true)
            ctx.lineTo(0, height)
            ctx.closePath()
            ctx.fill()
        }
        onVisibleChanged: requestPaint()
        Component.onCompleted: requestPaint()
    }

    Fillet { x: frame.t;                     y: Theme.topInset }                                  // oben links
    Fillet { x: frame.width - frame.t - frame.r; y: Theme.topInset;                 rotation: 90 }  // oben rechts
    Fillet { x: frame.width - frame.t - frame.r; y: frame.height - frame.t - frame.r; rotation: 180 } // unten rechts
    Fillet { x: frame.t;                     y: frame.height - frame.t - frame.r; rotation: 270 }  // unten links
}
