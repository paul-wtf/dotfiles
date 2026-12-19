pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var low: []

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
                            label: kind.length > 0 ? kind.charAt(0).toUpperCase() + kind.slice(1) : dev.name,
                            percent: dev.percent
                        })
                    }
                    root.low = next
                } catch (e) {}
            }
        }
    }
}
