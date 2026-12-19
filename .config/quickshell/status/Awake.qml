pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    property bool on: false
    property real until: 0
    property real now: Date.now()

    readonly property string remaining: {
        const mins = Math.max(0, Math.ceil((until - now) / 60000))
        return Math.floor(mins / 60) + ":" + String(mins % 60).padStart(2, "0")
    }

    function toggle() {
        if (on) off()
        else on = true
    }

    function forMinutes(n: int) {
        if (n <= 0) {
            off()
            return
        }
        now = Date.now()
        until = now + n * 60000
        on = true
    }

    function off() {
        on = false
        until = 0
    }

    Timer {
        interval: 1000
        running: root.on && root.until > 0
        repeat: true
        onTriggered: {
            root.now = Date.now()
            if (root.now >= root.until) root.off()
        }
    }
}
