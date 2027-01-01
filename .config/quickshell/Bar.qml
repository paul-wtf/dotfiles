import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Services.Mpris
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: bar

    signal panelToggled()

    Process {
        id: rofiProc
        command: ["rofi", "-show", "drun"]
    }

    function launchRofi() { rofiProc.running = true }

    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight
    exclusiveZone:  Theme.barHeight
    color: Theme.barBg

    property string clockTime:   Qt.formatTime(new Date(), "hh:mm")
    property string windowTitle: ""

    // ── Battery (nur Laptop) ───────────────────────────────────────────────────
    property int    batteryCapacity:   -1   // -1 = kein Akku / noch nicht gelesen
    property string batteryStatus:     ""   // Charging / Discharging / Full / Not charging
    property real   batteryEnergyNow:  0    // µWh
    property real   batteryEnergyFull: 0    // µWh
    property var    batteryPowerHistory: [] // letzte Leistungswerte (µW) fuer die Glaettung
    readonly property bool batteryCharging: batteryStatus === "Charging" || batteryStatus === "Full"

    // Geglaettete Leistung in Watt (gleitender Mittel ueber die History). Battery-
    // Leistung schwankt stark; der Mittelwert beruhigt Anzeige und Schaetzung.
    readonly property real batteryPowerW: {
        var h = batteryPowerHistory
        if (h.length === 0) return 0
        var sum = 0
        for (var i = 0; i < h.length; i++) sum += h[i]
        return (sum / h.length) / 1e6
    }

    // Restlaufzeit in Minuten aus geglaetteter Leistung; -1 = unbekannt.
    readonly property int batteryMinutes: {
        if (batteryPowerW <= 0) return -1
        var pw = batteryPowerW * 1e6   // zurueck in µW
        if (batteryStatus === "Discharging" && batteryEnergyNow > 0)
            return Math.round(batteryEnergyNow / pw * 60)
        if (batteryStatus === "Charging" && batteryEnergyFull > batteryEnergyNow)
            return Math.round((batteryEnergyFull - batteryEnergyNow) / pw * 60)
        return -1
    }

    // Restlaufzeit als "1h 41m". Leer, wenn keine Schaetzung moeglich.
    readonly property string batteryTimeText: {
        if (batteryMinutes < 0) return ""
        var h = Math.floor(batteryMinutes / 60)
        var m = batteryMinutes % 60
        var t = h > 0 ? (h + "h " + m + "m") : (m + "m")
        return batteryCharging ? (t + " bis voll") : ("~" + t + " übrig")
    }

    readonly property string batteryIcon: {
        if (batteryCapacity < 0) return ""
        if (batteryCharging)     return "󰂄"   // Ladeblitz
        var lvls = ["󰂎","󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]  // 0..100 in 10%-Schritten
        var idx = Math.round(batteryCapacity / 10)
        return lvls[Math.max(0, Math.min(10, idx))]
    }
    readonly property color batteryColor: {
        if (batteryCharging)         return Theme.clrGreen
        if (batteryCapacity <= 15)   return Theme.clrRed
        if (batteryCapacity <= 30)   return Theme.clrYellow
        return Theme.clrText
    }

    // ── Stats overlay ────────────────────────────────────────────────────────
    signal statsToggled()
    readonly property real centerIslandWidth: centerIsland.width

    // ── Music overlay ─────────────────────────────────────────────────────────
    signal musicToggled()
    readonly property real musicIslandX:     musicIsland.x
    readonly property real musicIslandWidth: musicIsland.width

    // ── Claude & Antigravity usage ───────────────────────────────────────────
    signal claudeToggled(string provider)
    readonly property real claudeIslandX:     claudeIsland.x
    readonly property real claudeIslandWidth: claudeIsland.width

    // ── Visualizer state ─────────────────────────────────────────────────────
    property var  barValues:   []
    property bool hasAudio:    false
    property real silenceSecs: 0

    Timer {
        interval: 500; running: true; repeat: true
        onTriggered: {
            var loud = bar.barValues.some(v => v > 2)
            if (loud) {
                bar.hasAudio    = true
                bar.silenceSecs = 0
            } else {
                bar.silenceSecs += 0.5
                if (bar.silenceSecs >= 4) bar.hasAudio = false
            }
        }
    }

    Process {
        id: cavaProc
        command: ["cava", "-p",
                  Qt.resolvedUrl("scripts/cava-bar.ini").toString().replace("file://", "")]
        running: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                var parts = d.trim().split(" ")
                if (parts.length > 1)
                    bar.barValues = parts.map(v => Math.max(0, parseInt(v) || 0))
            }
        }
        onRunningChanged: if (!running) cavaRestartTimer.restart()
    }

    Timer {
        id: cavaRestartTimer
        interval: 1000
        repeat: false
        onTriggered: cavaProc.running = true
    }

    // ── MPRIS ─────────────────────────────────────────────────────────────────
    readonly property var activePlayer: MediaPlayers.active
    property string songText: {
        if (!activePlayer) return ""
        var t = activePlayer.trackTitle  || ""
        var a = activePlayer.trackArtist || ""
        if (a && t) return a + "  –  " + t
        return t || a
    }

    property real trackPosition: 0
    property real trackLength:   activePlayer ? (activePlayer.length ?? 0) : 0

    onActivePlayerChanged: trackPosition = activePlayer ? (activePlayer.position ?? 0) : 0

    // Tick position forward every second while playing
    Timer {
        interval: 1000; repeat: true
        running: bar.activePlayer !== null &&
                 bar.activePlayer.playbackState === MprisPlaybackState.Playing
        onTriggered: {
            if (bar.activePlayer)
                bar.trackPosition = bar.activePlayer.position ?? (bar.trackPosition + 1)
        }
    }

    function formatTime(s) {
        if (!s || s <= 0) return "0:00"
        s = Math.floor(s)
        var m = Math.floor(s / 60)
        s = s % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: bar.clockTime = Qt.formatTime(new Date(), "hh:mm")
    }

    // ── Battery (nur Laptop; auf dem Desktop liefert das Skript nichts) ────────
    Process {
        id: batteryProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/battery.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                if (!d.trim()) return
                var parts = d.trim().split(" ")
                bar.batteryCapacity   = parseInt(parts[0])
                bar.batteryStatus     = parts[1] || ""
                var pw = parts.length > 2 ? (parseFloat(parts[2]) || 0) : 0   // µW
                bar.batteryEnergyNow  = parts.length > 3 ? (parseFloat(parts[3]) || 0) : 0
                bar.batteryEnergyFull = parts.length > 4 ? (parseFloat(parts[4]) || 0) : 0
                if (pw > 0) {
                    var h = bar.batteryPowerHistory.slice()
                    h.push(pw)
                    while (h.length > 15) h.shift()   // ~30 s Fenster (Poll alle 2 s)
                    bar.batteryPowerHistory = h
                }
            }
        }
    }

    // ── Active window title ───────────────────────────────────────────────────
    Process {
        id: winTitleProc
        command: ["sh", "-c", "hyprctl activewindow -j | jq -r '.title // \"\"'"]
        running: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => bar.windowTitle = d.trim()
        }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!batteryProc.running)  batteryProc.running  = true
            if (!winTitleProc.running) winTitleProc.running = true
        }
    }

    // ── Layout ───────────────────────────────────────────────────────────────
    Item {
        anchors.fill: parent

        // ── Left island: Workspaces + Buttons ───────────────────────────────
        Item {
            id: leftIsland
            anchors { left: parent.left; top: parent.top; topMargin: 2 }
            height: 40
            clip: true
            width: leftRow.implicitWidth + 16

            RowLayout {
                id: leftRow
                anchors.centerIn: parent
                spacing: 4

                // Sortiertes Workspace-Modell (IDs 1–10)
                Item {
                    id: wsHolder
                    property var wsList: {
                        var ws = []
                        var all = Hyprland.workspaces.values
                        for (var i = 0; i < all.length; i++) {
                            var w = all[i]
                            if (w.id >= 1 && w.id <= 10) ws.push(w)
                        }
                        ws.sort(function(a, b) { return a.id - b.id })
                        return ws
                    }
                    property int activeIdx: {
                        var act = Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                  ? Hyprland.focusedMonitor.activeWorkspace.id : -1
                        for (var i = 0; i < wsList.length; i++)
                            if (wsList[i].id === act) return i
                        return -1
                    }
                    visible: false
                }

                // ── Capsule mit gleitendem Akzent-Indikator ────────────────────
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    // implicit*, nicht width/height: das RowLayout layoutet nach
                    // impliziter Groesse und wuerde explizite Masse auf 0 druecken.
                    implicitWidth:  wsRow.width + 6
                    implicitHeight: 28
                    radius: height / 2
                    color:  Theme.clrSurface0

                    // Indikator hinter den Ziffern: gleitet mit Überschwingen
                    Rectangle {
                        id: wsIndicator
                        visible: wsHolder.activeIdx >= 0
                        x: 3 + wsHolder.activeIdx * (24 + 4)
                        y: 3
                        width: 22; height: 22
                        radius: height / 2
                        color: Theme.wsActiveBg
                        Behavior on x {
                            NumberAnimation {
                                duration: Theme.durNormal
                                easing.type: Easing.OutBack
                                easing.overshoot: 1.2
                            }
                        }
                    }

                    Row {
                        id: wsRow
                        x: 3
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Repeater {
                            model: wsHolder.wsList
                            delegate: Item {
                                required property var modelData
                                required property int index
                                property bool isActive: index === wsHolder.activeIdx
                                width: 24; height: 22
                                Text {
                                    anchors.centerIn: parent
                                    text:  modelData.id
                                    color: parent.isActive ? Theme.wsActiveFg : Theme.clrSubtext0
                                    font  { family: "JetBrainsMono Nerd Font"; pixelSize: 12; bold: parent.isActive }
                                    Behavior on color { ColorAnimation { duration: Theme.durFast } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    // With binds:workspace_back_and_forth, focusing the current
                                    // workspace would leave it.
                                    onClicked: if (!parent.isActive) Hyprland.dispatch("hl.dsp.focus({ workspace = " + modelData.id + " })")
                                    cursorShape: Qt.PointingHandCursor
                                }
                            }
                        }
                    }
                }

                // Side panel toggle
                BarButton {
                    icon:      "󰍜"
                    iconColor: Theme.statIcon
                    onClicked: bar.panelToggled()
                }

                // Rofi launcher button
                BarButton {
                    icon:      "󰍉"
                    iconColor: Theme.statIcon
                    onClicked: bar.launchRofi()
                }
            }
        }

        // ── Window title island ───────────────────────────────────────────────
        Item {
            id: windowIsland
            anchors { left: leftIsland.right; leftMargin: 8; top: parent.top; topMargin: 2 }
            height:  40
            visible: bar.windowTitle.length > 0
            implicitWidth: Math.min(winRow.implicitWidth + 20, 280)
            clip: true

            RowLayout {
                id: winRow
                anchors.centerIn: parent
                spacing: 6
                Text {
                    text:  "󰖯"
                    color: Theme.statIcon
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                }
                Text {
                    text:  bar.windowTitle
                    color: Theme.clrText
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                    elide: Text.ElideRight
                    Layout.maximumWidth: 230
                }
            }
        }

        // ── Music island: track + controls + progress + visualizer ───────────
        Item {
            id: musicIsland
            anchors { right: rightIsland.left; rightMargin: 8; top: parent.top; topMargin: 2 }
            height:  40
            // Auf dem Laptop wird die Media-Island ausgeblendet (zu wenig Platz).
            visible: bar.activePlayer !== null && !Host.isLaptop
            width:   musicRow.implicitWidth + 20

            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }

            RowLayout {
                id: musicRow
                anchors.centerIn: parent
                spacing: 8

                // Icon (klick öffnet Overlay)
                Text {
                    text:  "󰝚"
                    color: Theme.statIcon
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: bar.musicToggled()
                        cursorShape: Qt.PointingHandCursor
                    }
                }

                // Scrolling title (klick öffnet Overlay)
                Marquee {
                    implicitWidth: 180
                    Layout.alignment: Qt.AlignVCenter
                    text:  bar.songText
                    color: Theme.clrText
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: bar.musicToggled()
                        cursorShape: Qt.PointingHandCursor
                    }
                }

                // Controls
                Text {
                    text: "󰒮"
                    color: Theme.clrSubtext0
                    font  { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (bar.activePlayer) bar.activePlayer.previous() }
                    }
                }
                Text {
                    text: (bar.activePlayer && bar.activePlayer.playbackState === MprisPlaybackState.Playing)
                          ? "󰏥" : "󰐊"
                    color: Theme.clrSky
                    font  { family: "JetBrainsMono Nerd Font"; pixelSize: 16 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!bar.activePlayer) return
                            if (bar.activePlayer.playbackState === MprisPlaybackState.Playing)
                                bar.activePlayer.pause()
                            else
                                bar.activePlayer.play()
                        }
                    }
                }
                Text {
                    text: "󰒭"
                    color: Theme.clrSubtext0
                    font  { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (bar.activePlayer) bar.activePlayer.next() }
                    }
                }

                // Progress
                Text {
                    text:  bar.formatTime(bar.trackPosition)
                    color: Theme.clrSubtext0
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }

                Item {
                    implicitWidth: 90
                    implicitHeight: 4
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: 2
                        color: Theme.clrSurface1
                    }
                    Rectangle {
                        width: bar.trackLength > 0
                               ? parent.width * Math.min(bar.trackPosition / bar.trackLength, 1)
                               : 0
                        height: parent.height
                        radius: 2
                        color: Theme.clrSky
                    }
                    MouseArea {
                        anchors { fill: parent; margins: -6 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (bar.activePlayer && bar.trackLength > 0) {
                                var pos = Math.max(0, Math.min(mouse.x / width, 1)) * bar.trackLength
                                bar.activePlayer.position = pos
                                bar.trackPosition = pos
                            }
                        }
                    }
                }

                Text {
                    text:  bar.formatTime(bar.trackLength)
                    color: Theme.clrSubtext0
                    font   { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }

                // Visualizer
                Item {
                    implicitWidth:  vizBars.implicitWidth
                    implicitHeight: 26
                    opacity: bar.hasAudio ? 1.0 : 0.0
                    visible: opacity > 0
                    Layout.alignment: Qt.AlignVCenter

                    Behavior on opacity { NumberAnimation { duration: 700 } }

                    Row {
                        id: vizBars
                        anchors.centerIn: parent
                        spacing: 1

                        Repeater {
                            model: bar.barValues.length > 0 ? Math.min(bar.barValues.length, 44) : 44
                            delegate: Item {
                                required property int index
                                width:  2
                                height: 26

                                property real val: (index < bar.barValues.length)
                                                   ? bar.barValues[index] / 100.0 : 0.0

                                Rectangle {
                                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                                    width:  parent.width
                                    height: Math.max(2, parent.height * parent.val)
                                    radius: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Vertical
                                        GradientStop { position: 0.0; color: Theme.vizBarTop }
                                        GradientStop { position: 1.0; color: Qt.rgba(Theme.clrSky.r, Theme.clrSky.g, Theme.clrSky.b, 0.4) }
                                    }
                                    Behavior on height { NumberAnimation { duration: 55; easing.type: Easing.OutQuad } }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Lyrics island: current and next line of the Tidal track ──────────
        Item {
            id: lyricsIsland
            readonly property real room:
                (musicIsland.visible ? musicIsland.x : rightIsland.x) - 16
                - (centerIsland.x + centerIsland.width)
            anchors {
                right: musicIsland.visible ? musicIsland.left : rightIsland.left
                rightMargin: 8; top: parent.top; topMargin: 2
            }
            height:  40
            visible: !Host.isLaptop && RadiantLyrics.synced && RadiantLyrics.belongTo(bar.activePlayer) && room >= 200
            width:   Math.min(460, room)
            clip:    true

            ListView {
                id: barLyrics
                readonly property int rowHeight: 16
                anchors {
                    left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12
                    verticalCenter: parent.verticalCenter
                }
                height: rowHeight * 2 + spacing
                spacing: 1
                clip: true
                interactive: false
                model: RadiantLyrics.lines
                currentIndex: RadiantLyrics.currentIndex
                highlight: Item {}
                highlightRangeMode: ListView.StrictlyEnforceRange
                preferredHighlightBegin: 0
                preferredHighlightEnd: rowHeight
                highlightMoveDuration: 380
                highlightMoveVelocity: -1

                delegate: Item {
                    id: lyricRow
                    required property var modelData
                    required property int index
                    readonly property int  offset:  index - RadiantLyrics.currentIndex
                    readonly property bool current: offset === 0
                    readonly property var  words:   offset === 0 || offset === -1 ? RadiantLyrics.wordsOf(modelData) : []
                    readonly property bool wordView: words.length > 0 && wordRow.implicitWidth <= width
                    width:   barLyrics.width
                    height:  barLyrics.rowHeight
                    opacity: current ? 1.0 : offset === 1 ? 0.6 : 0.0
                    scale:   current ? 1.0 : 0.9
                    Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.InOutQuad } }
                    Behavior on scale   { NumberAnimation { duration: 380; easing.type: Easing.InOutQuad } }

                    Text {
                        anchors.fill: parent
                        visible: !lyricRow.wordView
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        textFormat: Text.StyledText
                        text: RadiantLyrics.styledLine(lyricRow.modelData, lyricRow.index, Theme.accent)
                        color: RadiantLyrics.showsProgress(lyricRow.modelData, lyricRow.index) ? Qt.alpha(Theme.clrText, 0.4)
                             : lyricRow.current ? Theme.clrText : Theme.clrSubtext0
                        font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                        Behavior on color { ColorAnimation { duration: 380 } }
                    }

                    TextMetrics { id: spaceMetrics; font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 } text: " " }

                    Row {
                        id: wordRow
                        anchors.centerIn: parent
                        visible: lyricRow.wordView
                        spacing: spaceMetrics.advanceWidth

                        Repeater {
                            model: lyricRow.words
                            delegate: Row {
                                id: wordItem
                                required property var modelData

                                Repeater {
                                    model: wordItem.modelData.syllables
                                    // Canvas, because a Text can't fill its glyphs with a gradient; this
                                    // is the QML side of Radiant's background-clip: text wipe.
                                    delegate: Canvas {
                                        id: syllable
                                        required property var modelData
                                        readonly property real progress: RadiantLyrics.progressOf(modelData)
                                        readonly property real feather: 9
                                        readonly property color sung: Theme.accent
                                        readonly property color unsung: Qt.rgba(Theme.clrText.r, Theme.clrText.g, Theme.clrText.b,
                                                                                wordItem.modelData.bg ? 0.25 : 0.4)
                                        readonly property string fontSpec:
                                            (wordItem.modelData.bg ? "italic " : "") + "12px \"JetBrainsMono Nerd Font\""
                                        width:  metrics.advanceWidth
                                        height: barLyrics.rowHeight
                                        onProgressChanged: requestPaint()
                                        onSungChanged:     requestPaint()
                                        onWidthChanged:    requestPaint()

                                        TextMetrics {
                                            id: metrics
                                            text: syllable.modelData.text
                                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 12; italic: wordItem.modelData.bg }
                                        }

                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.reset()
                                            ctx.font = fontSpec
                                            ctx.textBaseline = "middle"
                                            var w = Math.max(1, width)
                                            var edge = -feather / 2 + progress * (w + feather)
                                            var from = Math.max(0, Math.min(1, (edge - feather / 2) / w))
                                            var to   = Math.max(0, Math.min(1, (edge + feather / 2) / w))
                                            var g = ctx.createLinearGradient(0, 0, w, 0)
                                            g.addColorStop(0, progress > 0 ? sung : unsung)
                                            g.addColorStop(from, progress > 0 ? sung : unsung)
                                            g.addColorStop(to, progress >= 1 ? sung : unsung)
                                            g.addColorStop(1, progress >= 1 ? sung : unsung)
                                            ctx.fillStyle = g
                                            ctx.fillText(modelData.text, 0, height / 2)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: bar.musicToggled()
                cursorShape: Qt.PointingHandCursor
            }
        }

        // ── Claude & Antigravity island: plan limits ─────────────────────────
        Item {
            id: claudeIsland
            anchors {
                left: windowIsland.visible ? windowIsland.right : leftIsland.right
                leftMargin: 8; top: parent.top; topMargin: 2
            }
            height:  40
            visible: Usage.claudeLimits.length > 0 || Usage.agyLimits.length > 0
            width:   claudeRow.implicitWidth + 20

            RowLayout {
                id: claudeRow
                anchors.centerIn: parent
                spacing: 10
                StatItem {
                    id: claudeStat
                    visible: Usage.claudeLimits.length > 0
                    opacity: Usage.claudeStale ? 0.5 : 1.0
                    icon: "󰚩"
                    value: Usage.claudePercent("Woche")
                    iconColor: Theme.statIcon
                    textColor: Usage.claudeColor
                }
                StatItem {
                    id: agyStat
                    visible: Usage.agyLimits.length > 0
                    opacity: Usage.agyStale ? 0.5 : 1.0
                    icon: "󰊭"
                    value: Usage.agyPercent("5h") + " · " + Usage.agyPercent("Woche")
                    iconColor: Theme.statIcon
                    textColor: Usage.agyColor
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: mouse => bar.claudeToggled(
                    agyStat.visible && (!claudeStat.visible || mouse.x >= claudeRow.x + agyStat.x - 6)
                        ? "antigravity" : "claude")
                cursorShape: Qt.PointingHandCursor
            }
        }

        // ── Center island: Stats ─────────────────────────────────────────────
        Item {
            id: centerIsland
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 2 }
            height: 40
            width: statsRow.implicitWidth + 24

            RowLayout {
                id: statsRow
                anchors.centerIn: parent
                spacing: 14

                StatItem { icon: "󰻠"; value: SysStats.cpuUsage + "%"; valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰓅"; value: SysStats.cpuClock;        valueChars: 7; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󱐋"; value: SysStats.cpuPower;        valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰔏"; value: SysStats.cpuTemp + "°C";  valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }

                StatItem { icon: "󰍛"; value: SysStats.ramUsed + "G";   valueChars: 5; iconColor: Theme.statIcon; textColor: Theme.clrText }

                StatItem { icon: "󰢮"; value: SysStats.gpuUsage + "%";  valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰓅"; value: SysStats.gpuClock;         valueChars: 7; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󱐋"; value: SysStats.gpuPower;         valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰔏"; value: SysStats.gpuTemp + "°C";   valueChars: 4; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰆧"; value: SysStats.gpuVram;          valueChars: 6; iconColor: Theme.statIcon; textColor: Theme.clrText }

                StatItem { icon: "󰁆"; value: SysStats.netDown; valueChars: 5; iconColor: Theme.statIcon; textColor: Theme.clrText }
                StatItem { icon: "󰁞"; value: SysStats.netUp;   valueChars: 5; iconColor: Theme.statIcon; textColor: Theme.clrText }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: bar.statsToggled()
                cursorShape: Qt.PointingHandCursor
            }
        }

        // ── Right island: Tray + Clock + Power ──────────────────────────────
        Item {
            id: rightIsland
            anchors { right: parent.right; top: parent.top; topMargin: 2 }
            height: 40
            width: rightRow.implicitWidth + 16

            RowLayout {
                id: rightRow
                anchors.centerIn: parent
                spacing: 8

                // System Tray
                RowLayout {
                    spacing: 10
                    Layout.alignment: Qt.AlignVCenter
                    Repeater {
                        model: SystemTray.items
                        delegate: Item {
                            required property SystemTrayItem modelData
                            width: 20; height: 20
                            Layout.alignment: Qt.AlignVCenter
                            QsMenuAnchor {
                                id: trayMenu
                                menu: modelData.menu
                                anchor.window: bar
                            }
                            TrayIcon {
                                anchors.fill: parent
                                source: modelData.icon
                                inColor: trayMouse.containsMouse || trayMouse.pressed
                            }
                            MouseArea {
                                id: trayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton || modelData.onlyMenu) {
                                        var pos = mapToItem(bar.contentItem, 0, height)
                                        trayMenu.anchor.rect = Qt.rect(pos.x, pos.y, width, 0)
                                        trayMenu.open()
                                    } else {
                                        modelData.activate()
                                    }
                                }
                                cursorShape: Qt.PointingHandCursor
                            }
                        }
                    }
                }

                // Battery (nur Laptop): ein Modul, aber Prozent/Watt/Zeit durch
                // eigene Farbe (+ Blitz-Icon bei Watt) statt nur Leerzeichen getrennt.
                Row {
                    visible: Host.isLaptop && bar.batteryCapacity >= 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 10

                    Text {
                        text:  bar.batteryIcon + " " + bar.batteryCapacity + "%"
                        color: bar.batteryColor
                        font  { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: true }
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        visible: bar.batteryPowerW > 0
                        text:  "󱐋 " + Math.round(bar.batteryPowerW) + "W"
                        color: Theme.clrPeach
                        font  { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        visible: bar.batteryTimeText.length > 0
                        text:  bar.batteryTimeText
                        color: Theme.clrSubtext0
                        font  { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // Clock
                Text {
                    text:  "󰃰 " + bar.clockTime
                    color: Theme.clockColor
                    font  { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: true }
                    Layout.alignment: Qt.AlignVCenter
                }

                // Power menu
                BarButton {
                    icon:      "󰐥"
                    iconColor: Theme.clrSubtext0
                    onClicked: bar.powerMenu()
                }
            }
        }
    }

    function powerMenu() {
        var proc = Qt.createQmlObject(
            'import Quickshell.Io; Process { command: ["/bin/sh", "-c", "$HOME/.config/quickshell/scripts/powermenu.sh"] }',
            bar
        )
        proc.running = true
    }
}
