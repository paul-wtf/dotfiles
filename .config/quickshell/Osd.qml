import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

PanelWindow {
    id: osd

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool sinkMuted: sink?.audio?.muted ?? false
    readonly property bool micMuted: source?.audio?.muted ?? false

    property string mode: "volume"
    property bool shown: false
    // Binding the nodes reports their current state once; that is not a change.
    property bool armed: false

    PwObjectTracker { objects: [osd.sink, osd.source] }

    Timer { interval: 1500; running: true; onTriggered: osd.armed = true }
    Timer { id: hideTimer; interval: 1500; onTriggered: osd.shown = false }

    function show(m) {
        if (!armed)
            return
        mode = m
        shown = true
        hideTimer.restart()
    }

    onVolumeChanged: show("volume")
    onSinkMutedChanged: show("volume")
    onMicMutedChanged: show("mic")

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-osd"
    anchors.bottom: true
    margins.bottom: 90
    exclusiveZone: -1
    color: "transparent"
    visible: shown
    mask: Region {}

    readonly property int pad: Theme.shadowEnabled ? 24 : 0
    implicitWidth: 300 + pad
    implicitHeight: 52 + pad

    Rectangle {
        anchors.centerIn: parent
        width: 300
        height: 52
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
            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
            spacing: 12

            Text {
                text: osd.mode === "mic"
                      ? (osd.micMuted ? "󰍭" : "󰍬")
                      : (osd.sinkMuted ? "󰝟" : osd.volume < 0.34 ? "󰕿" : osd.volume < 0.67 ? "󰖀" : "󰕾")
                color: (osd.mode === "mic" ? osd.micMuted : osd.sinkMuted) ? Theme.clrRed : Theme.clrSky
                font { pixelSize: 20; family: "JetBrainsMono Nerd Font" }
            }

            Text {
                visible: osd.mode === "mic"
                Layout.fillWidth: true
                text: osd.micMuted ? "Microphone muted" : "Microphone on"
                color: Theme.clrText
                font { pixelSize: 13; family: "JetBrainsMono Nerd Font" }
            }

            Rectangle {
                visible: osd.mode === "volume"
                Layout.fillWidth: true
                height: 6
                radius: 3
                color: Theme.clrSurface0

                Rectangle {
                    width: parent.width * Math.min(osd.volume, 1)
                    height: parent.height
                    radius: parent.radius
                    color: osd.sinkMuted ? Theme.clrSubtext0 : Theme.clrSky
                    Behavior on width { NumberAnimation { duration: 80 } }
                }
            }

            Text {
                visible: osd.mode === "volume"
                text: Math.round(osd.volume * 100) + "%"
                color: Theme.clrText
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: 40
                font { pixelSize: 13; family: "JetBrainsMono Nerd Font" }
            }
        }
    }
}
