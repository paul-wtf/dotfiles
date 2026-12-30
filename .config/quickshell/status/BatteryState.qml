pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var low: []
    property bool primed: false

    Connections {
        target: StatusPolling
        function onEnabledChanged() { root.primed = false }
    }

    Timer {
        interval: 300000
        running: StatusPolling.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }

    Process {
        id: proc
        command: ["bash", Qt.resolvedUrl("../scripts/peripheral-battery.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                try {
                    const devices = JSON.parse(d)
                    const held = {}
                    for (const old of root.low)
                        held[old.name] = true
                    const next = []
                    for (const dev of devices) {
                        const stays = held[dev.name] === true && dev.percent < 25 && !dev.charging
                        const enters = dev.percent < 20 && !dev.charging
                        if (!stays && !enters)
                            continue
                        const kind = dev.kind ?? ""
                        next.push({
                            name: dev.name,
                            kind: kind,
                            label: kind === "mouse" ? "Mouse" : dev.name,
                            percent: dev.percent
                        })
                    }
                    root.low = next
                    // The script also prints an empty list when solaar fails.
                    if (devices.length > 0) root.primed = true
                } catch (e) {}
            }
        }
    }
}
