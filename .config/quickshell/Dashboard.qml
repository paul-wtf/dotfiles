import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts
import qs.edge
import qs.status

// Full-screen dashboard for the XENEON EDGE touch strip (2560x720). It sits on
// the bottom layer, so a window moved to that workspace still covers it.
PanelWindow {
    id: dash

    // Down and up share one scale.
    readonly property real netMax: Math.max(1, ...SysStats.netDownHistory, ...SysStats.netUpHistory) * 1.2

    property var  player: null
    readonly property real trackLength: player?.length ?? 0

    property bool dndEnabled: false
    signal dndToggled()
    signal overviewRequested()
    signal claudeRequested()
    signal powerRequested()
    signal specialRequested(string name)
    signal mainFocusRequested()
    signal panelRequested()
    signal searchRequested()

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property bool playing: player?.playbackState === MprisPlaybackState.Playing
    readonly property bool showLyrics: RadiantLyrics.model !== null && RadiantLyrics.belongTo(player)

    // The cover grows once it is known that no lyrics will come, not in the gap
    // between two tracks.
    property bool bigCover: false
    onShowLyricsChanged: if (showLyrics) bigCover = false
    Timer {
        id: coverGrow
        // 10 s is the backstop for a lookup that never ends, well past the 4 s
        // RadiantLyrics waits before asking TIDAL. 0 still waits for the event
        // loop, so a change of player has settled.
        interval: !RadiantLyrics.belongTo(dash.player) || RadiantLyrics.lyricsMissing ? 0 : 10000
        // Without a backdrop there is no art, and CoverArt still holds the last cover.
        running: dash.player !== null && dash.backdrop && !dash.showLyrics && !dash.bigCover
        onTriggered: dash.bigCover = true
    }

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "edge-dashboard"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: Theme.panelBgDeep

    // Radiant Lyrics' backdrop from the current cover; cards turn translucent over it.
    // On a track change the art URL goes empty for a moment; that must not blank it.
    readonly property string artUrl: player?.trackArtUrl ?? ""
    property bool backdrop: false
    onBackdropChanged: if (!backdrop) bigCover = false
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
        return [clockText(clock), powerText(power), temp + "°C"].filter(t => t !== "").join("  ·  ")
    }

    KawarpBackdrop {
        id: backdropView
        anchors.fill: parent
        visible: dash.backdrop
        source: MediaPlayers.tidalArt(dash.artUrl, 160)
        playing: dash.playing
    }

    // TIDAL's crossfade into the next track starts both cover transitions early.
    property real crossfadeSeen: 0
    Connections {
        target: RadiantLyrics
        function onCrossfadeChanged() {
            const x = RadiantLyrics.crossfade
            if (!x || x.at === dash.crossfadeSeen || !RadiantLyrics.belongTo(dash.player)
                    || Date.now() >= x.at + x.spanMs)
                return
            dash.crossfadeSeen = x.at
            coverView.preempt(MediaPlayers.tidalArt(x.coverUrl, 640), x.at, x.spanMs)
            backdropView.preempt(MediaPlayers.tidalArt(x.coverUrl, 160), x.at + x.spanMs)
            if (x.title)
                dash.announce(x.title, x.artist ?? "", x.at + x.spanMs / 2, x.at + x.spanMs + 2000)
        }
        function onTrackIdChanged() {
            if (coverGrow.running)
                coverGrow.restart()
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
        // The next player must not start out large and shrink for its lyrics.
        if (!player)
            bigCover = false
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

    component TouchButton: EdgeCard {
        id: btn
        property string icon
        property string label
        property bool active: false
        signal tapped()

        Layout.fillWidth: true
        Layout.fillHeight: true
        overBackdrop: dash.backdrop
        pressed: tap.pressed
        Binding on color {
            when: btn.active
            value: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
        }
        border.width: active ? 1 : 0
        border.color: Theme.accent

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 4
            Text {
                Layout.alignment: Qt.AlignHCenter
                text: btn.icon
                color: btn.active ? Theme.accent : Theme.clrText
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

    component StatCard: EdgeCard {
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

        overBackdrop: dash.backdrop
        Layout.fillWidth: true
        Layout.fillHeight: true

        ColumnLayout {
            anchors { fill: parent; margins: 14 }
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                Text { text: stat.icon + "  " + stat.title; color: stat.tint; font { family: dash.font; pixelSize: 15; bold: true } }
                Item { Layout.fillWidth: true }
                Text { text: stat.value; color: Theme.clrText; font { family: dash.font; pixelSize: 22; bold: true } }
            }
            // An empty Text keeps its line, so the four graphs stay level.
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: stat.detail
                elide: Text.ElideRight
                color: stat.history2.length ? stat.tint2 : Theme.clrSubtext0
                font { family: dash.font; pixelSize: 14 }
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

        // ── Clock, status, week, usage and tray ───────────────────────────────
        ColumnLayout {
            Layout.preferredWidth: 500
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 14

            Text {
                text: Qt.formatTime(dash.now, "HH:mm")
                color: Theme.accent
                font { family: dash.font; pixelSize: 128; bold: true }
            }
            Text {
                text: dash.now.toLocaleDateString(Qt.locale("de_DE"), "dddd, d. MMMM yyyy")
                color: Theme.clrSubtext0
                font { family: dash.font; pixelSize: 22 }
            }

            StatusChips {
                Layout.fillWidth: true
                // Two rows of chips, reserved so that nothing below moves.
                Layout.preferredHeight: 60
                onMainFocusRequested: dash.mainFocusRequested()
            }
            WeekStrip {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 92
                now: dash.now
                overBackdrop: dash.backdrop
            }
            UsageCard {
                Layout.fillWidth: true
                overBackdrop: dash.backdrop
                onTapped: dash.claudeRequested()
            }
            TrayCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                overBackdrop: dash.backdrop
                onPowerRequested: dash.powerRequested()
                onMainFocusRequested: dash.mainFocusRequested()
            }
        }

        WorkspaceMap {
            Layout.preferredWidth: 540
            Layout.fillHeight: true
            overBackdrop: dash.backdrop
            live: dash.visible
            onSpecialRequested: name => dash.specialRequested(name)
            onMainFocusRequested: dash.mainFocusRequested()
        }

        // ── System stats and touch buttons ────────────────────────────────────
        ColumnLayout {
            Layout.preferredWidth: 620
            Layout.fillWidth: false
            Layout.fillHeight: true
            spacing: 14

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 2
                rowSpacing: 14
                columnSpacing: 14
                uniformCellWidths: true
                uniformCellHeights: true

                StatCard { icon: "󰻠"; title: "CPU"; tint: Theme.clrGreen; value: SysStats.cpuUsage + "%"; detail: dash.details(SysStats.cpuClock, SysStats.cpuPower, SysStats.cpuTemp); history: SysStats.cpuHistory }
                StatCard { icon: "󰢮"; title: "GPU"; tint: Theme.clrTeal; value: SysStats.gpuUsage + "%"; detail: dash.details(SysStats.gpuClock, SysStats.gpuPower, SysStats.gpuTemp); history: SysStats.gpuHistory }
                StatCard { icon: "󰍛"; title: "RAM"; tint: Theme.clrMauve; value: SysStats.ramUsed + " GB"; detail: ""; history: SysStats.ramHistory; maxValue: 64 }
                StatCard { icon: "󰈀"; title: "NET"; tint: Theme.clrBlue; value: "↓ " + SysStats.netDown; detail: "↑ " + SysStats.netUp; history: SysStats.netDownHistory; maxValue: dash.netMax
                           history2: SysStats.netUpHistory; tint2: Theme.clrPeach }
            }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 268
                columns: 4
                rowSpacing: 14
                columnSpacing: 14
                uniformCellWidths: true
                uniformCellHeights: true

                TouchButton { icon: "󰂛"; label: "DND"; active: dash.dndEnabled; onTapped: dash.dndToggled() }
                TouchButton { icon: "󰅶"; label: "Awake"; active: Awake.on; onTapped: Awake.toggle() }
                TouchButton { icon: "󰹑"; label: "Screenshot"; onTapped: dash.run("screenshot save") }
                TouchButton { icon: "󰕰"; label: "Overview"; onTapped: dash.overviewRequested() }
                TouchButton {
                    icon: "󰝚"
                    label: "Music"
                    // With binds:workspace_back_and_forth, a second tap would leave it.
                    onTapped: if (Hyprland.focusedMonitor?.activeWorkspace?.id !== 4) Hyprland.dispatch("hl.dsp.focus({ workspace = 4 })")
                }
                TouchButton { icon: "󰌾"; label: "Lock"; onTapped: dash.run("loginctl lock-session") }
                TouchButton { icon: "󰍜"; label: "Panel"; onTapped: dash.panelRequested() }
                TouchButton { icon: "󰍉"; label: "Search"; onTapped: dash.searchRequested() }
            }
        }

        // ── Now playing and lyrics ────────────────────────────────────────────
        EdgeCard {
            Layout.fillWidth: true
            Layout.fillHeight: true
            overBackdrop: dash.backdrop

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
                    // Keeps the controls where they are when the cover leaves the row.
                    Layout.minimumHeight: 132
                    spacing: 20

                    Item {
                        id: coverSlot
                        Layout.preferredWidth: 132
                        Layout.preferredHeight: 132
                        visible: !dash.bigCover

                        CoverArt {
                            id: coverView
                            parent: dash.bigCover ? stage : coverSlot
                            anchors.centerIn: parent
                            width: Math.min(parent.width, parent.height)
                            height: width
                            radius: 12
                            source: MediaPlayers.tidalArt(dash.artUrl, 640)
                            onSwapStarting: source => CoverAccent.request(source)
                            // The sampler will most likely fail too and fall back to teal.
                            onLoadFailed: source => CoverAccent.request(source)
                        }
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
                                color: Theme.accent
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
                                        color: Theme.accent
                                    }
                                }
                                Rectangle {
                                    width: scrub.dragging ? 20 : 12
                                    height: width
                                    radius: width / 2
                                    x: scrub.width * scrub.frac - width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.accent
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
                            EdgeCard {
                                id: control
                                required property var modelData
                                required property int index
                                width: index === 1 ? 84 : 68
                                height: width
                                radius: width / 2
                                overBackdrop: dash.backdrop
                                pressed: ctl.pressed
                                Binding on color {
                                    when: control.index === 1 || !control.pressed
                                    value: control.index === 1 ? Theme.accent : "transparent"
                                }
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

                Item {
                    id: stage
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Radiant Lyrics' view, fed by the RadiantBridge Luna plugin.
                    LyricsView {
                        anchors.fill: parent
                        visible: dash.showLyrics
                        seek: ms => {
                            if (!dash.player) return
                            dash.player.position = ms / 1000
                            if (!dash.playing) dash.player.play()
                        }
                    }
                }
            }
        }
    }

    // Hyprland focuses the touched monitor before the dashboard sees the finger.
    // On press, so a control that leads to another monitor on release still wins.
    // On top, because a MouseArea hides its press from handlers below it.
    Item {
        anchors.fill: parent
        PointHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onActiveChanged: if (active) dash.mainFocusRequested()
        }
        // Each follows one finger, and every touch-down moves the focus again.
        PointHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onActiveChanged: if (active) dash.mainFocusRequested()
        }
    }
}
