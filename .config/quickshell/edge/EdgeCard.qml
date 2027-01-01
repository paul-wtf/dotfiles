import QtQuick
import qs

Rectangle {
    property bool pressed: false

    radius: 16
    color: pressed ? Theme.clrSurface1 : Theme.clrSurface0
}
