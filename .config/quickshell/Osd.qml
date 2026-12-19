import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.status

PanelWindow {
    id: osd

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool sinkMuted: sink?.audio?.muted ?? false
    readonly property bool micMuted: source?.audio?.muted ?? false

    // RØDECaster Duo: every fader sends CC 15 (position 0-127) on its own MIDI
    // channel, 0-based as aseqdump prints it. A mute button sends CC 27 = 1 on
    // press and 0 on release, not its state, so a press toggles. Neither the
    // fader positions nor the mutes can be queried, so the last known state is
    // kept on disk and applied again at start.
    // Channels with a sink play straight to the D200, not through the Duo's
    // mix; their fader and mute set that sink's volume here.
    readonly property var rodeChannels: ({
        0: { name: "Mic",       icon: "󰍬" },
        1: { name: "Music",     icon: "󰝚" },
        2: { name: "Browser",   icon: "󰖟", sink: "sink_rode_browser" },
        3: { name: "Game",      icon: "󰊗", sink: "sink_rode_game" },
        4: { name: "Desktop",   icon: "󰍹", sink: "sink_rode_virtuala" },
        7: { name: "Bluetooth", icon: "󰂯" },
        8: { name: "Soundpads", icon: "󰐹" }
    })
    property var rodeLevels: ({})
    property var rodeMutes: ({})
    property bool rodeStateLoaded: false
    // Setting the Desktop sink moves the default sink's volume, which would
    // otherwise replace the channel OSD with the plain volume OSD.
    property real rodeSetAt: 0

    readonly property var rodeSinkNames: Object.values(rodeChannels).map(c => c.sink).filter(s => s)
    readonly property var rodeSinkNodes: Pipewire.nodes.values.filter(n => rodeSinkNames.includes(n.name))

    function rodeChannelOf(sinkName) {
        for (const ch in rodeChannels)
            if (rodeChannels[ch].sink === sinkName)
                return ch
        return -1
    }

    function applyRode(node) {
        const ch = rodeChannelOf(node?.name)
        if (ch < 0 || !rodeStateLoaded || !node.ready || !node.audio)
            return
        rodeSetAt = Date.now()
        if (rodeLevels[ch] !== undefined)
            node.audio.volume = rodeLevels[ch]
        if (rodeMutes[ch] !== undefined)
            node.audio.muted = rodeMutes[ch]
    }

    // Covers the shell starting before PipeWire and the sinks coming back after a restart.
    Variants {
        model: osd.rodeSinkNodes
        delegate: Connections {
            required property PwNode modelData
            target: modelData
            function onReadyChanged() { osd.applyRode(modelData) }
            Component.onCompleted: osd.applyRode(modelData)
        }
    }

    FileView {
        id: rodeState
        path: Theme.stateDir + "/rode-channels.json"
        printErrors: false
        onLoaded: {
            try {
                const s = JSON.parse(text())
                osd.rodeLevels = s.levels ?? {}
                osd.rodeMutes = s.mutes ?? {}
            } catch (e) {}
            MicState.rodeMicMuted = osd.rodeMutes[0] ?? false
            osd.rodeStateLoaded = true
            osd.rodeSinkNodes.forEach(n => osd.applyRode(n))
        }
        onLoadFailed: osd.rodeStateLoaded = true
    }
    Timer {
        id: rodeSave
        interval: 1000
        onTriggered: rodeState.setText(JSON.stringify({ levels: osd.rodeLevels, mutes: osd.rodeMutes }) + "\n")
    }

    Connections {
        target: MicState
        function onRodeMicReset() {
            osd.rodeMutes[0] = false
            MicState.rodeMicMuted = false
            rodeSave.restart()
        }
    }

    property string mode: "volume"
    property string label: ""
    property string icon: ""
    property real level: -1
    property bool muted: false
    property bool shown: false
    // Binding the nodes reports their current state once; that is not a change.
    property bool armed: false
    // Track changes stay silent like notifications (DND, fullscreen).
    property bool trackQuiet: false

    PwObjectTracker { objects: [osd.sink, osd.source].concat(osd.rodeSinkNodes) }

    Timer { interval: 1500; running: true; onTriggered: osd.armed = true }
    Timer { id: hideTimer; interval: 1500; onTriggered: osd.shown = false }

    function show(ms) {
        if (!armed)
            return
        shown = true
        hideTimer.interval = ms ?? 1500
        hideTimer.restart()
    }

    // ── Track change ─────────────────────────────────────────────────────────
    readonly property var player: MediaPlayers.active
    readonly property string trackKey: player ? (player.trackTitle ?? "") + "\n" + (player.trackArtist ?? "") : ""
    property string trackTitle: ""
    property string trackArtist: ""
    property string trackArt: ""
    // The player sends title, artist and cover one by one.
    onTrackKeyChanged: trackSettle.restart()
    Timer {
        id: trackSettle
        interval: 300
        onTriggered: {
            const p = osd.player
            if (!p || !p.trackTitle || osd.trackQuiet || p.playbackState !== MprisPlaybackState.Playing)
                return
            osd.mode = "track"
            osd.trackTitle = p.trackTitle
            osd.trackArtist = p.trackArtist ?? ""
            osd.trackArt = p.trackArtUrl ?? ""
            osd.show(3500)
        }
    }

    function showVolume() {
        mode = "volume"
        label = ""
        muted = sinkMuted
        level = Math.min(volume, 1)
        icon = sinkMuted ? "󰝟" : volume < 0.34 ? "󰕿" : volume < 0.67 ? "󰖀" : "󰕾"
        show()
    }

    function showMic() {
        mode = "mic"
        label = micMuted ? "Microphone muted" : "Microphone on"
        muted = micMuted
        level = -1
        icon = micMuted ? "󰍭" : "󰍬"
        show()
    }

    onVolumeChanged: if (Date.now() - rodeSetAt > 500) showVolume()
    onSinkMutedChanged: if (Date.now() - rodeSetAt > 500) showVolume()
    onMicMutedChanged: showMic()

    function handleMidi(line) {
        const m = /Control change\s+(\d+), controller (\d+), value (\d+)/.exec(line)
        if (!m)
            return
        const ch = Number(m[1]), cc = Number(m[2]), value = Number(m[3])
        const info = rodeChannels[ch]
        if (!info)
            return
        if (cc === 15)
            rodeLevels[ch] = value / 127
        else if (cc === 27 && value > 0)
            rodeMutes[ch] = !(rodeMutes[ch] ?? false)
        else
            return

        if (info.sink) {
            const node = rodeSinkNodes.find(n => n.name === info.sink)
            if (node)
                applyRode(node)
        }
        if (ch === 0)
            MicState.rodeMicMuted = rodeMutes[0] ?? false
        rodeSave.restart()

        mode = "rode"
        label = info.name
        icon = info.icon
        level = rodeLevels[ch] ?? -1
        muted = rodeMutes[ch] ?? false
        show()
    }

    // A missing Duo makes aseqdump exit at once, so it is retried until the device shows up.
    Process {
        id: midiProc
        command: ["stdbuf", "-oL", "aseqdump", "-p", "RODECaster Duo"]
        running: true
        stdout: SplitParser { onRead: line => osd.handleMidi(line) }
        onExited: midiRetry.start()
    }
    Timer { id: midiRetry; interval: 10000; onTriggered: midiProc.running = true }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-osd"
    anchors.bottom: true
    margins.bottom: 90
    exclusiveZone: -1
    color: "transparent"
    visible: shown
    mask: Region {}

    readonly property int pad: Theme.shadowEnabled ? 24 : 0
    readonly property bool isTrack: mode === "track"
    implicitWidth: (isTrack ? 400 : 340) + pad
    implicitHeight: (isTrack ? 72 : 52) + pad

    Rectangle {
        anchors.centerIn: parent
        width: osd.isTrack ? 400 : 340
        height: osd.isTrack ? 72 : 52
        radius: Theme.notifRadius
        color: Theme.notifBg
        border.width: Theme.notifBorderWidth
        border.color: Theme.borderColor(0.3)

        layer.enabled: Theme.shadowEnabled
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.45)
            shadowBlur: 0.9
            shadowVerticalOffset: 4
        }

        RowLayout {
            visible: osd.isTrack
            anchors { fill: parent; leftMargin: 12; rightMargin: 16 }
            spacing: 12

            CoverArt {
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                radius: 8
                visible: osd.trackArt !== ""
                source: osd.trackArt
                // Only quick skips while the OSD is up get the wave.
                animated: osd.visible
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: osd.trackTitle
                    color: Theme.clrText
                    elide: Text.ElideRight
                    font { pixelSize: 14; bold: true; family: "JetBrainsMono Nerd Font" }
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: osd.trackArtist
                    color: Theme.accent
                    elide: Text.ElideRight
                    font { pixelSize: 12; family: "JetBrainsMono Nerd Font" }
                }
            }
            Text {
                text: "󰝚"
                color: Theme.accent
                font { pixelSize: 20; family: "JetBrainsMono Nerd Font" }
            }
        }

        RowLayout {
            visible: !osd.isTrack
            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
            spacing: 12

            Text {
                text: osd.icon
                color: osd.muted ? Theme.clrRed : Theme.accent
                font { pixelSize: 20; family: "JetBrainsMono Nerd Font" }
            }

            Text {
                visible: osd.label !== ""
                Layout.fillWidth: osd.level < 0
                Layout.preferredWidth: osd.level < 0 ? -1 : 80
                text: osd.mode === "rode" && osd.level < 0
                      ? osd.label + (osd.muted ? " muted" : " unmuted")
                      : osd.label
                color: Theme.clrText
                elide: Text.ElideRight
                font { pixelSize: 13; family: "JetBrainsMono Nerd Font" }
            }

            Rectangle {
                visible: osd.level >= 0
                Layout.fillWidth: true
                height: 6
                radius: 3
                color: Theme.clrSurface0

                Rectangle {
                    width: parent.width * Math.max(osd.level, 0)
                    height: parent.height
                    radius: parent.radius
                    color: osd.muted ? Theme.clrSubtext0 : Theme.accent
                    Behavior on width { NumberAnimation { duration: 80 } }
                }
            }

            Text {
                visible: osd.level >= 0
                text: osd.muted ? "muted" : Math.round(osd.level * 100) + "%"
                color: osd.muted ? Theme.clrRed : Theme.clrText
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: 48
                font { pixelSize: 13; family: "JetBrainsMono Nerd Font" }
            }
        }
    }
}
