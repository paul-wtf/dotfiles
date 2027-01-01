pragma Singleton
import Quickshell
import QtQuick
import "accent.js" as Accent

// The accent colour of the cover on show. AccentSampler measures `pendingUrl`.
Singleton {
    id: root

    readonly property bool valid: state.valid
    readonly property color color: Qt.hsla(state.hsl.h, state.hsl.s, state.hsl.l, 1)
    readonly property string hex: Accent.hslToHex(state.hsl.h, state.hsl.s, state.hsl.l)
    // Not a binding: a cached cover is answered from within its change signal.
    property string pendingUrl: ""

    // On while a CoverArt is on show and requests its own covers: it changes
    // later than the player, or earlier in TIDAL's crossfade.
    property bool driven: false

    // The size the dashboard's cover has, so both ways lead to the same url.
    readonly property string artUrl: MediaPlayers.tidalArt(MediaPlayers.active?.trackArtUrl ?? "", 640)

    QtObject {
        id: state
        property string url: ""
        property bool valid: false
        property var hsl: ({ h: 0, s: 0, l: 0 })
    }

    onArtUrlChanged: follow()
    onDrivenChanged: follow()
    Component.onCompleted: follow()

    function follow() {
        if (artUrl === "") {
            // Empty for a moment on every track change.
            if (state.url !== "")
                gone.start()
            return
        }
        gone.stop()
        if (!driven || state.url === "")
            request(artUrl)
    }

    function request(url: string) {
        if (!Theme.coverAccent)
            return
        // A cover that finishes loading after its player has gone.
        if (artUrl === "" && !gone.running)
            return
        if (url === "" || url === state.url)
            return
        state.url = url
        deadline.restart()
        pendingUrl = url
    }

    function report(url: string, hsl) {
        if (url === "" || url !== pendingUrl)
            return
        deadline.stop()
        if (hsl)
            state.hsl = { h: Accent.avoidAlert(hsl.h), s: hsl.s, l: hsl.l }
        state.valid = !!hsl
        pendingUrl = ""
    }

    Timer {
        id: gone
        interval: 1500
        onTriggered: {
            deadline.stop()
            state.url = ""
            state.valid = false
            root.pendingUrl = ""
        }
    }

    // The request stays open: a sampler on a hidden window answers once shown.
    Timer {
        id: deadline
        interval: 5000
        onTriggered: state.valid = false
    }
}
