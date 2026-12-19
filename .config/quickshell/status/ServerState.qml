pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var down: []
    property int keys: 0
    property real now: Date.now()
    property real lastFullSuccess: Date.now()

    readonly property bool unknown: keys > 0 && now - lastFullSuccess > 600000

    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now()
            // One run can take 15 s per key and page, so it must not overlap the next.
            if (!proc.running) proc.running = true
        }
    }

    Process {
        id: proc
        command: ["bash", Qt.resolvedUrl("../scripts/hetrix-status.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                try {
                    const s = JSON.parse(d)
                    root.down = s.down ?? []
                    root.keys = s.keys ?? 0
                    if ((s.failed ?? 0) === 0)
                        root.lastFullSuccess = Date.now()
                    root.now = Date.now()
                } catch (e) {}
            }
        }
    }
}
