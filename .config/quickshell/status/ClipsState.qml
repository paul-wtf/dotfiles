pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property bool uploading: false
    property int queued: 0
    property bool failed: false
    property real savedAt: 0
    property bool failureDismissed: false
    property bool savedRecently: false
    property bool primed: false

    readonly property bool failedShown: failed && !failureDismissed

    function dismissFailure() {
        failureDismissed = true
    }

    function reset() {
        uploading = false
        queued = 0
        failed = false
        savedAt = 0
    }

    Connections {
        target: StatusPolling
        function onEnabledChanged() { root.primed = false }
    }

    // A dismissal holds until the failure clears: the service rescans a
    // rejected clip every 30 minutes and refreshes failedAt each time.
    onFailedChanged: if (!failed) failureDismissed = false

    onSavedAtChanged: {
        if (savedAt > 0 && Date.now() / 1000 - savedAt < 5) {
            savedRecently = true
            savedTimer.restart()
        }
    }

    Timer {
        id: savedTimer
        interval: 5000
        onTriggered: root.savedRecently = false
    }

    // The service's runtime directory disappears whenever it stops, which a
    // file watch on the old path does not survive.
    Timer {
        interval: 2000
        running: StatusPolling.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: file.reload()
    }

    FileView {
        id: file
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/clips-upload/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: {
            root.reset()
            root.primed = true
        }
        onLoaded: {
            try {
                const s = JSON.parse(text())
                root.uploading = s.state === "uploading"
                root.queued = s.queued ?? 0
                root.failed = s.failed === true
                root.savedAt = s.savedAt ?? 0
                root.primed = true
            } catch (e) {
                root.reset()
            }
        }
    }
}
