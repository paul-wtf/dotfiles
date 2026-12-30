import QtQuick
import qs

Rectangle {
    id: chip

    required property StatusSource source
    property real maxWidth: Infinity
    signal clicked()

    readonly property color tint: Theme.toneColor(source.tone)
    readonly property real iconSpace: iconText.visible ? iconText.implicitWidth + 6 : 0
    readonly property real naturalWidth: 20 + iconSpace + label.implicitWidth

    width: Math.min(naturalWidth, maxWidth)
    height: 26
    radius: 13
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.14)

    Text {
        id: iconText
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: text.length > 0
        text: chip.source.icon
        color: chip.tint
        font { family: "JetBrainsMono Nerd Font"; pixelSize: 14 }
    }

    Text {
        id: label
        x: 10 + chip.iconSpace
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, chip.width - 20 - chip.iconSpace)
        text: chip.source.text
        color: chip.source.tone === "neutral" ? Theme.clrText : chip.tint
        font { family: "JetBrainsMono Nerd Font"; pixelSize: 12 }
        elide: Text.ElideRight
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.clicked()
    }
}
