import QtQuick
import "accent.js" as Accent

// Measures the cover CoverAccent asks for, or as soon as its window is shown: a
// Quickshell window that is not visible does not exist, and a Canvas cannot
// draw without one.
Item {
    Connections {
        target: CoverAccent
        function onPendingUrlChanged() { canvas.measure() }
    }

    Canvas {
        id: canvas
        width: 24
        height: 24

        property string held: ""

        onAvailableChanged: measure()
        Window.onWindowChanged: measure()
        onImageLoaded: measure()

        // Not in onPaint: that waits for a frame, which a sleeping monitor
        // never asks for.
        function measure() {
            const url = CoverAccent.pendingUrl
            if (held !== url) {
                if (held !== "")
                    unloadImage(held)
                held = url
                if (url !== "")
                    loadImage(url)
            }
            if (!available || !Window.window || url === "" || !isImageLoaded(url))
                return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.drawImage(url, 0, 0, width, height)
            CoverAccent.report(url, Accent.accentOf(ctx.getImageData(0, 0, width, height).data))
        }
    }
}
