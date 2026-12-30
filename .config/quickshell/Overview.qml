import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Workspace overview: every workspace as a card in its monitor's aspect ratio,
// with live captures of its windows. Click a card to switch, a window to focus
// it, drag a window onto another card to move it there.
PanelWindow {
    id: overview

    property bool open: false
    property var monitorAtOpen: null
    property var dragCard: null

    // Without a monitor it opens on the focused one.
    function toggle(monitor) {
        if (!open) {
            Hyprland.refreshMonitors()
            Hyprland.refreshWorkspaces()
            Hyprland.refreshToplevels()
            monitorAtOpen = monitor ?? Hyprland.focusedMonitor
        }
        open = !open
        dragCard = null
    }

    function run(dispatcher) {
        Hyprland.dispatch(dispatcher)
        open = false
    }

    function show(id) {
        // With binds:workspace_back_and_forth, focusing the current workspace
        // would leave it, for the Edge if the overview was opened from there.
        if (Hyprland.focusedMonitor?.activeWorkspace?.id === id)
            open = false
        else
            run("hl.dsp.focus({ workspace = " + id + " })")
    }

    screen: Quickshell.screens.find(s => s.name === (monitorAtOpen?.name ?? "")) ?? Quickshell.screens[0]
    visible: open
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-overview"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: Qt.rgba(Theme.clrCrust.r, Theme.clrCrust.g, Theme.clrCrust.b, 0.88)

    readonly property var workspaces: Hyprland.workspaces.values
        .filter(w => w.id > 0)
        .sort((a, b) => a.id - b.id)
    readonly property real cardWidth: Math.min(760, (width - 160) / 4)

    MouseArea {
        anchors.fill: parent
        onClicked: overview.open = false
    }

    Item {
        anchors.fill: parent
        focus: overview.open
        Keys.onEscapePressed: overview.open = false
        Keys.onPressed: event => {
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9)
                overview.show(event.key - Qt.Key_0)
        }
    }

    Flow {
        anchors.centerIn: parent
        width: Math.min(parent.width - 120, overview.cardWidth * 4 + spacing * 3)
        spacing: 28

        Repeater {
            model: overview.open ? overview.workspaces : []

            delegate: Item {
                id: card
                required property var modelData
                readonly property var ws: modelData
                readonly property var mon: ws.monitor
                readonly property real scale: overview.cardWidth / Math.max(mon?.width ?? 1, 1)
                readonly property bool current: mon?.activeWorkspace === ws

                width: overview.cardWidth
                height: (mon?.height ?? 1) * scale + 26
                z: overview.dragCard === card ? 10 : 0

                Text {
                    id: cardLabel
                    text: card.ws.id + (card.mon ? "  ·  " + card.mon.name : "")
                    color: card.current ? Theme.accent : Theme.clrSubtext0
                    font { pixelSize: 13; bold: card.current; family: "JetBrainsMono Nerd Font" }
                }

                Rectangle {
                    id: screenBox
                    anchors { top: cardLabel.bottom; topMargin: 6; left: parent.left; right: parent.right; bottom: parent.bottom }
                    radius: 10
                    clip: overview.dragCard !== card
                    color: Theme.clrBase
                    border.width: dropArea.containsDrag ? 3 : card.current ? 2 : 1
                    border.color: dropArea.containsDrag || card.current ? Theme.accent : Theme.clrSurface1

                    MouseArea {
                        anchors.fill: parent
                        onClicked: overview.show(card.ws.id)
                    }

                    DropArea {
                        id: dropArea
                        anchors.fill: parent
                        onDropped: drop => {
                            const address = drop.source?.address
                            if (address)
                                overview.run("hl.dsp.window.move({ workspace = " + card.ws.id +
                                             ", follow = false, window = 'address:" + address + "' })")
                        }
                    }

                    Repeater {
                        model: card.ws.toplevels.values

                        delegate: Item {
                            id: win
                            required property var modelData
                            readonly property var ipc: modelData.lastIpcObject ?? {}
                            readonly property string address: "0x" + modelData.address
                            readonly property var at: ipc.at ?? [0, 0]
                            readonly property var size: ipc.size ?? [0, 0]
                            readonly property bool dragging: dragArea.drag.active
                            onDraggingChanged: overview.dragCard = dragging ? card : null

                            visible: size[0] > 0 && !(ipc.hidden ?? false)
                            x: (at[0] - (card.mon?.x ?? 0)) * card.scale
                            y: (at[1] - (card.mon?.y ?? 0)) * card.scale
                            z: dragArea.drag.active ? 10 : (ipc.floating ? 2 : 1)
                            width: size[0] * card.scale
                            height: size[1] * card.scale

                            Drag.active: dragArea.drag.active
                            Drag.source: win
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: Theme.clrSurface0
                                border.width: 1
                                border.color: win.modelData.activated ? Theme.accent : Theme.clrSurface1
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    width: parent.width - 8
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: win.ipc.class ?? ""
                                    color: Theme.clrSubtext0
                                    font { pixelSize: 11; family: "JetBrainsMono Nerd Font" }
                                }

                                ScreencopyView {
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    captureSource: overview.open ? win.modelData.wayland : null
                                    live: true
                                }
                            }

                            MouseArea {
                                id: dragArea
                                anchors.fill: parent
                                drag.target: win
                                onClicked: overview.run("hl.dsp.focus({ window = 'address:" + win.address + "' })")
                                onReleased: {
                                    if (drag.active)
                                        win.Drag.drop()
                                    win.x = Qt.binding(() => (win.at[0] - (card.mon?.x ?? 0)) * card.scale)
                                    win.y = Qt.binding(() => (win.at[1] - (card.mon?.y ?? 0)) * card.scale)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
