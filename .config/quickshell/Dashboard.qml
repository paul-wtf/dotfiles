import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts
import qs.status

// Full-screen dashboard for the XENEON EDGE touch strip (2560x720). It sits on
// the bottom layer, so a window moved to that workspace still covers it.
PanelWindow {
    id: dash

    property string cpuUsage: "0";  property string cpuTemp: "0"
    property string cpuClock: "";   property string cpuPower: ""
    property string gpuUsage: "0";  property string gpuTemp: "0"
    property string gpuClock: "";   property string gpuPower: ""
    property string ramUsed:  "0.0"
    property string netDown:  "0K"; property string netUp: "0K"
    property var  cpuHistory:     []
    property var  gpuHistory:     []
    property var  ramHistory:     []
    property var  netDownHistory: []
    property var  netUpHistory:   []
    // Down and up share one scale.
    readonly property real netMax: Math.max(1, ...netDownHistory, ...netUpHistory) * 1.2

    property var  player: null
    property real trackLength: 0

    property bool dndEnabled: false
    signal dndToggled()
    signal overviewRequested()

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property bool playing: player?.playbackState === MprisPlaybackState.Playing
    readonly property bool showLyrics: RadiantLyrics.model !== null
                                       && (player?.identity ?? "").toLowerCase().includes("tidal")

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "edge-dashboard"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: Theme.panelBgDeep

    // Radiant Lyrics' backdrop from the current cover; cards turn translucent over it.
    // On a track change the art URL goes empty for a moment; that must not blank it.
    readonly property string artUrl: player?.trackArtUrl ?? ""
    property bool backdrop: false
    onArtUrlChanged: syncBackdrop()
    Component.onCompleted: { syncBackdrop(); titleSettle.restart() }
    function syncBackdrop() {
        if (artUrl !== "") {
            backdropOff.stop()
            backdrop = true
        } else {
            backdropOff.restart()
        }
    }
    Timer { id: backdropOff; interval: 1500; onTriggered: dash.backdrop = false }

    readonly property color cardColor: backdrop ? Qt.rgba(0, 0, 0, 0.32) : Theme.clrSurface0
    readonly property color cardPressed: backdrop ? Qt.rgba(1, 1, 1, 0.12) : Theme.clrSurface1

    // Follows the cover while one is shown, changing along with its transition.
    property color accent: backdrop && coverView.accentValid ? coverView.accent : Theme.accent
    Behavior on accent { ColorAnimation { duration: 1500; easing.type: Easing.InOutQuad } }

    // ── Playback position ─────────────────────────────────────────────────────
    // Read from the player four times a second; after a seek the bar holds the
    // target until the player reports a position near it.
    property real position: 0
    property real seekTarget: -1
    function readPosition() {
        position = player ? (player.position ?? 0) : 0
        if (seekTarget >= 0 && Math.abs(position - seekTarget) < 2)
            seekTarget = -1
    }
    Timer {
        interval: 250
        repeat: true
        running: dash.player !== null && (dash.playing || dash.seekTarget >= 0)
        onTriggered: dash.readPosition()
    }
    Timer { id: seekHold; interval: 1500; onTriggered: dash.seekTarget = -1 }
    readonly property real shownPosition: seekTarget >= 0 ? seekTarget : position

    function seekTo(s) {
        if (!player) return
        seekTarget = s
        seekHold.restart()
        player.position = s
    }

    function clockText(s) {
        const mhz = parseFloat(s)
        if (!(mhz > 0)) return ""
        return mhz >= 1000 ? (mhz / 1000).toFixed(2) + " GHz" : Math.round(mhz) + " MHz"
    }
    function powerText(s) {
        const w = parseFloat(s)
        return isNaN(w) ? "" : Math.round(w) + " W"
    }
    function details(clock, power, temp) {
        return [clockText(clock), powerText(power), temp + "°C"].filter(t => t !== "").join("  ·  ") + "  "
    }

    // TIDAL covers in the size Radiant uses for each spot (160 for the backdrop),
    // so the crossfade's URL and the track's own compare equal.
    function tidalArt(url, res) {
        return String(url).replace(/^(https:\/\/resources\.tidal\.com\/images\/.+\/)\d+x\d+/, "$1" + res + "x" + res)
    }

    KawarpBackdrop {
        id: backdropView
        anchors.fill: parent
        visible: dash.backdrop
        source: dash.tidalArt(dash.artUrl, 160)
        playing: dash.playing
    }

    // TIDAL's crossfade into the next track starts both cover transitions early.
    property real crossfadeSeen: 0
    Connections {
        target: RadiantLyrics
        function onCrossfadeChanged() {
            const x = RadiantLyrics.crossfade
            if (!x || x.at === dash.crossfadeSeen || !RadiantLyrics.isTidal(dash.player)
                    || Date.now() >= x.at + x.spanMs)
                return
            dash.crossfadeSeen = x.at
            coverView.preempt(dash.tidalArt(x.coverUrl, 640), x.at, x.spanMs)
            backdropView.preempt(dash.tidalArt(x.coverUrl, 160), x.at + x.spanMs)
            if (x.title)
                dash.announce(x.title, x.artist ?? "", x.at + x.spanMs / 2, x.at + x.spanMs + 2000)
        }
    }

    // ── Title and artist ──────────────────────────────────────────────────────
    // They fade over to the next track halfway through TIDAL's crossfade, as the
    // cover's pulse goes out, and on any other track change. When the player
    // reaches the announced track, its own names take over without a second
    // fade; if it has not 2 s after the crossfade, they fade back.
    readonly property string playerTitle: player?.trackTitle ?? ""
    readonly property string playerArtist: player?.trackArtist ?? ""
    property string shownTitle: ""
    property string shownArtist: ""
    property var early: null
    property bool earlyShown: false

    // Versions and features are bracketed differently by TIDAL and the player.
    function sameTrack(a, b) {
        const norm = s => s.toLowerCase().replace(/\s*[(\[][^)\]]*[)\]]/g, "").trim()
        return norm(a) === norm(b)
    }

    function announce(title, artist, showAtMs, dropAtMs) {
        early = { title: title, artist: artist }
        earlyShown = false
        earlyShow.interval = Math.max(0, showAtMs - Date.now())
        earlyShow.restart()
        earlyDrop.interval = Math.max(0, dropAtMs - Date.now())
        earlyDrop.restart()
    }
    function forgetEarly() {
        early = null
        earlyShown = false
        earlyShow.stop()
        earlyDrop.stop()
    }
    Timer {
        id: earlyShow
        onTriggered: if (dash.early) { dash.earlyShown = true; dash.retitle(dash.early.title, dash.early.artist, true) }
    }
    Timer {
        id: earlyDrop
        onTriggered: { dash.forgetEarly(); dash.retitle(dash.playerTitle, dash.playerArtist, true) }
    }

    // The player may send title and artist separately.
    onPlayerTitleChanged: titleSettle.restart()
    onPlayerArtistChanged: titleSettle.restart()
    onPlayerChanged: {
        seekTarget = -1
        readPosition()
        forgetEarly()
        titleSettle.restart()
    }
    Timer {
        id: titleSettle
        interval: 100
        onTriggered: {
            const arrived = dash.early && dash.earlyShown && dash.sameTrack(dash.playerTitle, dash.early.title)
            dash.forgetEarly()
            dash.retitle(dash.playerTitle, dash.playerArtist, !arrived && dash.shownTitle !== "")
        }
    }

    property string nextTitle: ""
    property string nextArtist: ""
    function retitle(title, artist, animate) {
        if (title === shownTitle && artist === shownArtist && !textSwap.running)
            return
        nextTitle = title
        nextArtist = artist
        if (!animate) {
            textSwap.stop()
            trackInfo.opacity = 1
            trackInfo.shift = 0
            shownTitle = title
            shownArtist = artist
            return
        }
        textSwap.restart()
    }
    SequentialAnimation {
        id: textSwap
        ParallelAnimation {
            NumberAnimation { target: trackInfo; property: "opacity"; to: 0; duration: 220; easing.type: Easing.InQuad }
            NumberAnimation { target: trackInfo; property: "shift"; to: -10; duration: 220; easing.type: Easing.InQuad }
        }
        ScriptAction {
            script: {
                dash.shownTitle = dash.nextTitle
                dash.shownArtist = dash.nextArtist
                trackInfo.shift = 10
            }
        }
        ParallelAnimation {
            NumberAnimation { target: trackInfo; property: "opacity"; to: 1; duration: 420; easing.type: Easing.OutCubic }
            NumberAnimation { target: trackInfo; property: "shift"; to: 0; duration: 420; easing.type: Easing.OutCubic }
        }
    }

    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: dash.now = new Date() }

    function run(cmd) {
        const p = Qt.createQmlObject("import Quickshell.Io; Process {}", dash)
        p.command = ["/bin/sh", "-c", cmd]
        p.exited.connect(() => p.destroy())
        p.running = true
    }

    function formatTime(s) {
        s = Math.max(0, Math.floor(s))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }

    component Card: Rectangle {
        color: dash.cardColor
        radius: 16
    }

    component TouchButton: Rectangle {
        id: btn
        property string icon
        property string label
        property bool active: false
        signal tapped()

        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 16
        color: active ? Qt.rgba(dash.accent.r, dash.accent.g, dash.accent.b, 0.22)
             : tap.pressed ? dash.cardPressed : dash.cardColor
        border.width: active ? 1 : 0
        border.color: dash.accent

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 4
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: btn.icon
                color: btn.active ? dash.accent : Theme.clrText
                font { family: dash.font; pixelSize: 30 }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: btn.label
                color: Theme.clrSubtext0
                font { family: dash.font; pixelSize: 13 }
            }
        }
        MouseArea { id: tap; anchors.fill: parent; onClicked: btn.tapped() }
    }

    component StatCard: Card {
        id: stat
        property string icon
        property string title
        property string value
        property string detail
        property color tint
        property var history: []
        // An optional second series on the same scale, e.g. upload under download.
        property var history2: []
        property color tint2
        property real maxValue: 100

        Layout.fillWidth: true
        Layout.fillHeight: true

        ColumnLayout {
            anchors { fill: parent; margins: 14 }
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                Text { text: stat.icon + "  " + stat.title; color: stat.tint; font { family: dash.font; pixelSize: 15; bold: true } }
                Item { Layout.fillWidth: true }
                Text { text: stat.detail; color: stat.history2.length ? stat.tint2 : Theme.clrSubtext0; font { family: dash.font; pixelSize: 14 } }
                Text { text: stat.value; color: Theme.clrText; font { family: dash.font; pixelSize: 22; bold: true } }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                MiniGraph {
                    anchors.fill: parent
                    history: stat.history
                    lineColor: stat.tint
                    maxValue: stat.maxValue
                    showLabel: false
                    scrolling: true
                }
                MiniGraph {
                    anchors.fill: parent
                    visible: stat.history2.length > 0
                    history: stat.history2
                    lineColor: stat.tint2
                    maxValue: stat.maxValue
                    showLabel: false
                    scrolling: true
                }
            }
        }
    }

    RowLayout {
        anchors { fill: parent; margins: 22 }
        spacing: 22

        // ── Clock and calendar ────────────────────────────────────────────────
        ColumnLayout {
            Layout.preferredWidth: 520
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 6

            Text {
                text: Qt.formatTime(dash.now, "HH:mm")
                color: dash.accent
                font { family: dash.font; pixelSize: 128; bold: true }
            }
            Text {
                text: dash.now.toLocaleDateString(Qt.locale("de_DE"), "dddd, d. MMMM yyyy")
                color: Theme.clrSubtext0
                font { family: dash.font; pixelSize: 22 }
            }

            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 12

                GridLayout {
                    id: cal
                    anchors { fill: parent; margins: 14 }
                    columns: 7
                    rowSpacing: 2
                    columnSpacing: 2

                    readonly property int year: dash.now.getFullYear()
                    readonly property int month: dash.now.getMonth()
                    // Monday-first offset of the 1st of the month.
                    readonly property int offset: (new Date(year, month, 1).getDay() + 6) % 7
                    readonly property int days: new Date(year, month + 1, 0).getDate()

                    Repeater {
                        model: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
                        Text {
                            required property string modelData
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            color: Theme.clrSubtext1
                            font { family: dash.font; pixelSize: 13; bold: true }
                        }
                    }
                    Repeater {
                        model: 42
                        Rectangle {
                            required property int index
                            readonly property int day: index - cal.offset + 1
                            readonly property bool inMonth: day >= 1 && day <= cal.days
                            readonly property bool today: inMonth && day === dash.now.getDate()
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 8
                            color: today ? dash.accent : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: parent.inMonth ? parent.day : ""
                                color: parent.today ? Theme.clrCrust : Theme.clrText
                                font { family: dash.font; pixelSize: 15; bold: parent.today }
                            }
                        }
                    }
                }
            }
        }

        // ── System stats and touch buttons ────────────────────────────────────
        ColumnLayout {
            Layout.preferredWidth: 980
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 14

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 2
                rowSpacing: 14
                columnSpacing: 14

                StatCard { icon: "󰻠"; title: "CPU"; tint: Theme.clrGreen; value: dash.cpuUsage + "%"; detail: dash.details(dash.cpuClock, dash.cpuPower, dash.cpuTemp); history: dash.cpuHistory }
                StatCard { icon: "󰢮"; title: "GPU"; tint: Theme.clrTeal; value: dash.gpuUsage + "%"; detail: dash.details(dash.gpuClock, dash.gpuPower, dash.gpuTemp); history: dash.gpuHistory }
                StatCard { icon: "󰍛"; title: "RAM"; tint: Theme.clrMauve; value: dash.ramUsed + " GB"; detail: ""; history: dash.ramHistory; maxValue: 64 }
                StatCard { icon: "󰈀"; title: "NET"; tint: Theme.clrBlue; value: "↓ " + dash.netDown; detail: "↑ " + dash.netUp + "  "; history: dash.netDownHistory; maxValue: dash.netMax
                           history2: dash.netUpHistory; tint2: Theme.clrPeach }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 104
                spacing: 14

                TouchButton { icon: "󰂛"; label: "DND"; active: dash.dndEnabled; onTapped: dash.dndToggled() }
                TouchButton { icon: "󰅶"; label: "Awake"; active: Awake.on; onTapped: Awake.toggle() }
                TouchButton { icon: "󰸉"; label: "Theme"; onTapped: Theme.toggle() }
                TouchButton { icon: "󰹑"; label: "Screenshot"; onTapped: dash.run("screenshot save") }
                TouchButton { icon: "󰕰"; label: "Overview"; onTapped: dash.overviewRequested() }
                TouchButton { icon: "󰝚"; label: "Music"; onTapped: Hyprland.dispatch("hl.dsp.focus({ workspace = 4 })") }
                TouchButton { icon: "󰌾"; label: "Lock"; onTapped: dash.run("loginctl lock-session") }
            }
        }

        // ── Now playing and lyrics ────────────────────────────────────────────
        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                anchors.centerIn: parent
                visible: !dash.player
                text: "󰝛  Nothing playing"
                color: Theme.clrSubtext0
                font { family: dash.font; pixelSize: 20 }
            }

            ColumnLayout {
                anchors { fill: parent; margins: 18 }
                visible: !!dash.player
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 20

                    CoverArt {
                        id: coverView
                        Layout.preferredWidth: 132
                        Layout.preferredHeight: 132
                        radius: 12
                        source: dash.tidalArt(dash.artUrl, 640)
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        ColumnLayout {
                            id: trackInfo
                            Layout.fillWidth: true
                            spacing: 4
                            property real shift: 0
                            transform: Translate { y: trackInfo.shift }

                            Marquee {
                                Layout.fillWidth: true
                                text: dash.shownTitle
                                color: Theme.clrText
                                font { family: dash.font; pixelSize: 26; bold: true }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: dash.shownArtist
                                color: dash.accent
                                elide: Text.ElideRight
                                font { family: dash.font; pixelSize: 18 }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 4
                            spacing: 10
                            Text {
                                text: dash.formatTime(scrub.dragging ? scrub.dragFrac * dash.trackLength : dash.shownPosition)
                                color: Theme.clrSubtext0
                                font { family: dash.font; pixelSize: 13 }
                            }
                            // Tap or drag to seek; the touch target is taller than the bar.
                            Item {
                                id: scrub
                                Layout.fillWidth: true
                                Layout.preferredHeight: 32
                                readonly property bool dragging: scrubArea.pressed
                                property real dragFrac: 0
                                readonly property real frac: dragging ? dragFrac
                                    : dash.trackLength > 0 ? Math.min(dash.shownPosition / dash.trackLength, 1) : 0

                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                    height: scrub.dragging ? 10 : 6
                                    radius: height / 2
                                    color: Theme.clrSurface1
                                    Behavior on height { NumberAnimation { duration: 120 } }
                                    Rectangle {
                                        width: parent.width * scrub.frac
                                        height: parent.height
                                        radius: parent.radius
                                        color: dash.accent
                                    }
                                }
                                Rectangle {
                                    width: scrub.dragging ? 20 : 12
                                    height: width
                                    radius: width / 2
                                    x: scrub.width * scrub.frac - width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: dash.accent
                                    visible: dash.trackLength > 0
                                    Behavior on width { NumberAnimation { duration: 120 } }
                                }
                                MouseArea {
                                    id: scrubArea
                                    anchors.fill: parent
                                    enabled: !!dash.player && dash.trackLength > 0
                                    preventStealing: true
                                    function fracAt(x) { return Math.max(0, Math.min(1, x / width)) }
                                    onPressed: m => scrub.dragFrac = fracAt(m.x)
                                    onPositionChanged: m => scrub.dragFrac = fracAt(m.x)
                                    onReleased: dash.seekTo(scrub.dragFrac * dash.trackLength)
                                }
                            }
                            Text { text: dash.formatTime(dash.trackLength); color: Theme.clrSubtext0; font { family: dash.font; pixelSize: 13 } }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 14
                        Repeater {
                            model: [
                                { icon: "󰒮", act: () => dash.player?.previous() },
                                { icon: dash.playing ? "󰏤" : "󰐊", act: () => dash.player?.togglePlaying() },
                                { icon: "󰒭", act: () => dash.player?.next() }
                            ]
                            Rectangle {
                                required property var modelData
                                required property int index
                                width: index === 1 ? 84 : 68
                                height: width
                                radius: width / 2
                                color: index === 1 ? dash.accent : (ctl.pressed ? dash.cardPressed : "transparent")
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.modelData.icon
                                    color: parent.index === 1 ? Theme.clrCrust : Theme.clrText
                                    font { family: dash.font; pixelSize: parent.index === 1 ? 38 : 32 }
                                }
                                MouseArea { id: ctl; anchors.fill: parent; onClicked: parent.modelData.act() }
                            }
                        }
                    }
                }

                // Radiant Lyrics' view, fed by the RadiantBridge Luna plugin.
                LyricsView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: dash.showLyrics
                    seek: ms => {
                        if (!dash.player) return
                        dash.player.position = ms / 1000
                        if (!dash.playing) dash.player.play()
                    }
                }
                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !dash.showLyrics
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: RadiantLyrics.connected ? "No synced lyrics for this track"
                                                  : "Lyrics need the RadiantBridge plugin in Tidal"
                    color: Theme.clrSubtext0
                    font { family: dash.font; pixelSize: 16 }
                }
            }
        }
    }
}
