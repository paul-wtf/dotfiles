pragma Singleton
import Quickshell
import Quickshell.Services.Pipewire
import QtQuick

Singleton {
    id: root

    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property bool sourceMuted: source?.audio?.muted ?? false
    property bool rodeMicMuted: false
    readonly property bool muted: sourceMuted || rodeMicMuted

    signal rodeMicReset()

    function unmuteSource() {
        if (source?.audio)
            source.audio.muted = false
    }

    PwObjectTracker { objects: [root.source] }
}
