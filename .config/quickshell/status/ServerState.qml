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
    property bool primed: false
    property bool polled: false

    readonly property bool unknown: keys > 0 && now - lastFullSuccess > 600000

    Connections {
        target: StatusPolling
        function onEnabledChanged() {
            root.primed = false
            root.polled = false
        }
    }

    Timer {
        interval: 60000
        running: StatusPolling.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }

    Process {
        id: proc
        command: ["bash", Qt.resolvedUrl("../scripts/hetrix-status.sh").toString().replace("file://", "")]
        onExited: {
            root.now = Date.now()
            root.polled = true
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                try {
                    const s = JSON.parse(d)
                    root.keys = s.keys ?? 0
                    const complete = (s.failed ?? 0) === 0
                    const polled = s.down ?? []
                    root.down = complete || root.unknown
                        ? polled
                        : root.down.concat(polled.filter(n => !root.down.includes(n)))
                    if (complete)
                        root.lastFullSuccess = Date.now()
                    // No keys: the keyring is still locked. Unknown: a key that
                    // keeps failing must not mute the others for good.
                    if (root.keys > 0 && (complete || root.unknown))
                        root.primed = true
                } catch (e) {}
            }
        }
    }
}
