import QtQuick
import qs

Rectangle {
    property bool overBackdrop: false
    property bool pressed: false

    radius: 16
    color: pressed ? (overBackdrop ? Theme.clrPressed : Theme.clrSurface1)
                   : (overBackdrop ? Qt.rgba(0, 0, 0, 0.32) : Theme.clrSurface0)
}
