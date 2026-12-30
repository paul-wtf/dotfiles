import QtQuick
import qs

Rectangle {
    property bool overBackdrop: false
    property bool pressed: false

    radius: 16
    color: pressed ? (overBackdrop ? Qt.rgba(1, 1, 1, 0.12) : Theme.clrSurface1)
                   : (overBackdrop ? Qt.rgba(0, 0, 0, 0.32) : Theme.clrSurface0)
}
