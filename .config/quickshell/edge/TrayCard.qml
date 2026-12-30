import Quickshell
import Quickshell.Services.SystemTray
import QtQuick
import qs

EdgeCard {
    id: card

    signal powerRequested()
    signal mainFocusRequested()

    Flickable {
        anchors {
            left: parent.left; leftMargin: 12
            right: power.left; rightMargin: 12
            verticalCenter: parent.verticalCenter
        }
        height: Math.min(contentHeight, card.height - 16)
        contentHeight: icons.height
        interactive: contentHeight > height
        clip: true

        Flow {
            id: icons
            width: parent.width

            Repeater {
                model: SystemTray.items

                Item {
                    id: cell

                    required property SystemTrayItem modelData

                    width: 48
                    height: 48

                    QsMenuAnchor {
                        id: menu
                        menu: cell.modelData.menu
                        anchor {
                            item: icon
                            edges: Edges.Top
                            gravity: Edges.Top
                        }
                    }
                    TrayIcon {
                        id: icon
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        source: cell.modelData.icon
                        inColor: hover.hovered || tap.pressed
                    }
                    HoverHandler {
                        id: hover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        id: tap
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        longPressThreshold: 0.5
                        onTapped: (point, button) => {
                            if (button === Qt.RightButton || cell.modelData.onlyMenu) {
                                menu.open()
                            } else {
                                card.mainFocusRequested()
                                cell.modelData.activate()
                            }
                        }
                        // The menu opens on release: opened under a held press, it
                        // takes the release and the icon stays pressed for good.
                        property bool held: false
                        onLongPressed: held = true
                        onCanceled: held = false
                        // Later: canceled comes after pressedChanged.
                        onPressedChanged: if (!pressed) Qt.callLater(openIfHeld)
                        function openIfHeld() {
                            if (!held) return
                            held = false
                            menu.open()
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: power
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        width: 64
        height: 64
        radius: 16
        color: powerTap.pressed ? Qt.rgba(1, 1, 1, 0.12) : "transparent"

        Text {
            anchors.centerIn: parent
            text: "󰐥"
            color: Theme.clrSubtext0
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 30 }
        }
        MouseArea {
            id: powerTap
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: card.powerRequested()
        }
    }
}
