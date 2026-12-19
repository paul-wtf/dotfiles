pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property bool reboot: false
    property int ageDays: 0

    Timer {
        interval: 600000
        running: StatusPolling.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }

    Process {
        id: proc
        command: ["bash", Qt.resolvedUrl("../scripts/nixos-state.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                try {
                    const s = JSON.parse(d)
                    root.reboot = s.reboot === true
                    root.ageDays = s.ageDays ?? 0
                } catch (e) {}
            }
        }
    }
}
