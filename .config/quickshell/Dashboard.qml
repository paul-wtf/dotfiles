import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts

// Full-screen dashboard for the XENEON EDGE touch strip (2560x720). It sits on
// the bottom layer, so a window moved to that workspace still covers it.
PanelWindow {
    id: dash

    property string cpuUsage: "0";  property string cpuTemp: "0"
    property string gpuUsage: "0";  property string gpuTemp: "0"
    property string ramUsed:  "0.0"
    property string netDown:  "0K"; property string netUp: "0K"
    property var  cpuHistory:     []
    property var  gpuHistory:     []
    property var  ramHistory:     []
    property var  netDownHistory: []
    property real netDownMax:     1000

    property var  player: null
    property real trackPosition: 0
    property real trackLength: 0

    property bool dndEnabled: false
    signal dndToggled()
    signal overviewRequested()

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property bool playing: player?.playbackState === MprisPlaybackState.Playing
    readonly property bool showLyrics: TidalLyrics.synced && TidalLyrics.isTidal(player)

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "edge-dashboard"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: Theme.panelBgDeep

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
        color: Theme.clrSurface0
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
        color: active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
             : tap.pressed ? Theme.clrSurface1 : Theme.clrSurface0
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

    component StatCard: Card {
        id: stat
        property string icon
        property string title
        property string value
        property string detail
        property color tint
        property var history: []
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
                Text { text: stat.detail; color: Theme.clrSubtext0; font { family: dash.font; pixelSize: 14 } }
                Text { text: stat.value; color: Theme.clrText; font { family: dash.font; pixelSize: 22; bold: true } }
            }
            MiniGraph {
                Layout.fillWidth: true
                Layout.fillHeight: true
                history: stat.history
                lineColor: stat.tint
                maxValue: stat.maxValue
                showLabel: false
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
                color: Theme.accent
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
                            color: today ? Theme.accent : "transparent"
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

                StatCard { icon: "󰻠"; title: "CPU"; tint: Theme.clrGreen; value: dash.cpuUsage + "%"; detail: dash.cpuTemp + "°C  "; history: dash.cpuHistory }
                StatCard { icon: "󰢮"; title: "GPU"; tint: Theme.clrTeal; value: dash.gpuUsage + "%"; detail: dash.gpuTemp + "°C  "; history: dash.gpuHistory }
                StatCard { icon: "󰍛"; title: "RAM"; tint: Theme.clrMauve; value: dash.ramUsed + " GB"; detail: ""; history: dash.ramHistory; maxValue: 64 }
                StatCard { icon: "󰈀"; title: "NET"; tint: Theme.clrBlue; value: "↓ " + dash.netDown; detail: "↑ " + dash.netUp + "  "; history: dash.netDownHistory; maxValue: dash.netDownMax }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 104
                spacing: 14

                TouchButton { icon: "󰂛"; label: "DND"; active: dash.dndEnabled; onTapped: dash.dndToggled() }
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
                    spacing: 20

                    Rectangle {
                        Layout.preferredWidth: 220
                        Layout.preferredHeight: 220
                        radius: 14
                        clip: true
                        color: Theme.clrSurface1
                        Image {
                            anchors.fill: parent
                            source: dash.player?.trackArtUrl ?? ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize { width: 440; height: 440 }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: dash.player?.trackTitle ?? ""
                            color: Theme.clrText
                            elide: Text.ElideRight
                            font { family: dash.font; pixelSize: 26; bold: true }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: dash.player?.trackArtist ?? ""
                            color: Theme.accent
                            elide: Text.ElideRight
                            font { family: dash.font; pixelSize: 18 }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: dash.player?.trackAlbum ?? ""
                            color: Theme.clrSubtext0
                            elide: Text.ElideRight
                            font { family: dash.font; pixelSize: 14 }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 10
                            spacing: 10
                            Text { text: dash.formatTime(dash.trackPosition); color: Theme.clrSubtext0; font { family: dash.font; pixelSize: 13 } }
                            Rectangle {
                                Layout.fillWidth: true
                                height: 6
                                radius: 3
                                color: Theme.clrSurface1
                                Rectangle {
                                    width: parent.width * (dash.trackLength > 0 ? Math.min(dash.trackPosition / dash.trackLength, 1) : 0)
                                    height: parent.height
                                    radius: 3
                                    color: Theme.accent
                                }
                            }
                            Text { text: dash.formatTime(dash.trackLength); color: Theme.clrSubtext0; font { family: dash.font; pixelSize: 13 } }
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 6
                            spacing: 18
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
                                    color: index === 1 ? Theme.accent : (ctl.pressed ? Theme.clrSurface1 : "transparent")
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
                }

                ListView {
                    id: lyrics
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: dash.showLyrics
                    clip: true
                    interactive: false
                    model: TidalLyrics.lines
                    currentIndex: TidalLyrics.currentIndex
                    highlight: Item {}
                    highlightRangeMode: ListView.ApplyRange
                    preferredHighlightBegin: height / 2 - 16
                    preferredHighlightEnd: height / 2 + 16
                    highlightMoveDuration: 350
                    highlightMoveVelocity: -1
                    spacing: 6

                    delegate: Text {
                        required property var modelData
                        required property int index
                        width: lyrics.width
                        textFormat: Text.StyledText
                        text: TidalLyrics.styledLine(modelData, index, Theme.accent)
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        color: index === TidalLyrics.currentIndex ? Theme.clrText : Theme.clrSubtext0
                        opacity: index === TidalLyrics.currentIndex ? 1.0 : 0.5
                        font { family: dash.font; pixelSize: 20; bold: index === TidalLyrics.currentIndex }
                    }
                }
            }
        }
    }
}
