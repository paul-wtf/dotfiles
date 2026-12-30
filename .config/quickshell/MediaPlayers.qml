pragma Singleton
import Quickshell
import Quickshell.Services.Mpris
import QtQuick

// The player the bar, side panel, music overlay and dashboard show: a playing
// music player first, then anything playing, then a paused music player.
Singleton {
    id: root

    readonly property var preferred: {
        const list = Mpris.players.values ?? []
        const music = p => /tidal|spotify|oxytide/.test(p.identity?.toLowerCase() ?? "")
        const playing = p => p.playbackState === MprisPlaybackState.Playing
        return list.find(p => music(p) && playing(p))
            ?? list.find(playing)
            ?? list.find(music)
            ?? list[0] ?? null
    }

    // A seek pauses the player for a moment; switching only once the choice has
    // held for 1.2 s keeps that from flashing another player's cover.
    property var active: null
    onPreferredChanged: settle()
    Component.onCompleted: settle()

    function settle() {
        const list = Mpris.players.values ?? []
        if (preferred === active) {
            hold.stop()
        } else if (!active || list.indexOf(active) < 0) {
            hold.stop()
            active = preferred
        } else {
            hold.restart()
        }
    }

    // TIDAL covers in the size Radiant uses for each spot (160 for the backdrop),
    // so the crossfade's URL and the track's own compare equal.
    function tidalArt(url, res) {
        return String(url).replace(/^(https:\/\/resources\.tidal\.com\/images\/.+\/)\d+x\d+/, "$1" + res + "x" + res)
    }

    Timer {
        id: hold
        interval: 1200
        onTriggered: root.active = root.preferred
    }
}
