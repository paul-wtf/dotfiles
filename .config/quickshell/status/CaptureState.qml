pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property bool replay: false
    property bool recording: false
    property bool streaming: false
    property bool graceOver: false
    property bool primed: false
    readonly property bool replayOff: !replay && !recording && !streaming && graceOver

    Connections {
        target: StatusPolling
        function onEnabledChanged() { root.primed = false }
    }

    Timer {
        interval: 60000
        running: true
        onTriggered: root.graceOver = true
    }

    Timer {
        interval: 2000
        running: StatusPolling.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!proc.running) proc.running = true
    }

    Process {
        id: proc
        command: ["bash", Qt.resolvedUrl("../scripts/gsr-state.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                try {
                    const s = JSON.parse(d)
                    root.replay = s.replay === true
                    root.recording = s.recording === true
                    root.streaming = s.streaming === true
                    root.primed = true
                } catch (e) {}
            }
        }
    }
}
