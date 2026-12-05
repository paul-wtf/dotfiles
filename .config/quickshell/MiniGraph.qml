import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var    history:   []
    property color  lineColor: Theme.clrBlue
    property string label:     ""
    property real   maxValue:  100
    property bool   showLabel: true
    // Glides one sample to the left per polling interval with a curved line,
    // instead of jumping on every sample.
    property bool   scrolling: false
    // Bar.appendHistory keeps this many samples.
    readonly property int capacity: 60

    spacing: 4

    property real shownMax: maxValue > 0 ? maxValue : 1
    Behavior on shownMax { enabled: root.scrolling; NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
    onShownMaxChanged: canvas.requestPaint()

    property real lastSampleAt: 0
    property real sampleGap: 2000
    onHistoryChanged: {
        if (scrolling) {
            const now = Date.now()
            if (lastSampleAt > 0)
                sampleGap = Math.min(5000, Math.max(500, now - lastSampleAt))
            lastSampleAt = now
            canvas.slidePending = true
        }
        canvas.requestPaint()
    }

    function yFor(v, h) {
        const pad = 3
        return h - pad - (Math.min(Math.max(v, 0), shownMax) / shownMax) * (h - pad * 2)
    }

    Item {
        id: plot
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true

        readonly property real step: root.scrolling ? width / (root.capacity - 2) : 0
        onWidthChanged: canvas.requestPaint()
        onHeightChanged: canvas.requestPaint()

        // One step wider than the plot: the newest sample starts just past the
        // right edge and arrives there as the next one comes in.
        Canvas {
            id: canvas
            width: plot.width + plot.step
            height: plot.height

            // Restarted once the new sample is painted, or the old picture
            // would jump back a step for a frame.
            property bool slidePending: false
            onPainted: if (slidePending) { slidePending = false; slide.restart() }

            NumberAnimation on x {
                id: slide
                running: false
                from: 0
                to: -plot.step
                duration: root.sampleGap
            }

            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var h = root.history
                if (!h || h.length < 2) return

                function rgba(c, a) {
                    return "rgba(" + Math.round(c.r * 255) + ","
                                   + Math.round(c.g * 255) + ","
                                   + Math.round(c.b * 255) + "," + a + ")"
                }

                var pts = []
                for (var i = 0; i < h.length; i++) {
                    var x = root.scrolling ? (root.capacity - h.length + i) * plot.step
                                           : (i / (h.length - 1)) * width
                    pts.push({ x: x, y: root.yFor(h[i], height) })
                }

                // Catmull-Rom through the samples when scrolling, straight segments otherwise.
                function trace() {
                    ctx.moveTo(pts[0].x, pts[0].y)
                    for (var i = 1; i < pts.length; i++) {
                        if (!root.scrolling) {
                            ctx.lineTo(pts[i].x, pts[i].y)
                            continue
                        }
                        var p0 = pts[Math.max(0, i - 2)], p1 = pts[i - 1]
                        var p2 = pts[i], p3 = pts[Math.min(pts.length - 1, i + 1)]
                        var lo = 3, hi = height - 3
                        ctx.bezierCurveTo(p1.x + (p2.x - p0.x) / 6, Math.min(hi, Math.max(lo, p1.y + (p2.y - p0.y) / 6)),
                                          p2.x - (p3.x - p1.x) / 6, Math.min(hi, Math.max(lo, p2.y - (p3.y - p1.y) / 6)),
                                          p2.x, p2.y)
                    }
                }

                // Filled area under line
                ctx.beginPath()
                trace()
                ctx.lineTo(pts[pts.length - 1].x, height)
                ctx.lineTo(pts[0].x, height)
                ctx.closePath()
                var grad = ctx.createLinearGradient(0, 0, 0, height)
                grad.addColorStop(0, rgba(root.lineColor, 0.28))
                grad.addColorStop(1, rgba(root.lineColor, 0.0))
                ctx.fillStyle = grad
                ctx.fill()

                // Line
                ctx.beginPath()
                ctx.strokeStyle = rgba(root.lineColor, 0.9)
                ctx.lineWidth   = 1.5
                ctx.lineJoin    = "round"
                trace()
                ctx.stroke()

                if (root.scrolling) return
                // Dot at latest value
                var lx = width
                var ly = pts[pts.length - 1].y
                ctx.beginPath()
                ctx.arc(lx - 0.5, ly, 2.5, 0, Math.PI * 2)
                ctx.fillStyle = rgba(root.lineColor, 1.0)
                ctx.fill()
            }
        }

        // The scrolling line crosses the right edge between the last two samples.
        Rectangle {
            visible: root.scrolling && root.history.length >= 2
            width: 5
            height: 5
            radius: 2.5
            x: plot.width - 3
            y: root.yFor(root.history[root.history.length - 1] ?? 0, plot.height) - 2.5
            color: root.lineColor
            Behavior on y { NumberAnimation { duration: root.sampleGap } }
        }
    }

    Text {
        visible: root.showLabel
        Layout.alignment: Qt.AlignHCenter
        text: {
            if (root.history.length === 0) return root.label
            var v = root.history[root.history.length - 1]
            var s = v < 10 ? v.toFixed(1) : Math.round(v).toString()
            return root.label ? (root.label + "  " + s) : s
        }
        color: Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.65)
        font { family: "JetBrainsMono Nerd Font"; pixelSize: 10 }
    }
}
