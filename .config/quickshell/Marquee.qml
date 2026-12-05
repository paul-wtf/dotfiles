import QtQuick

// A single line that scrolls back and forth when it does not fit.
Item {
    id: root

    property alias text: label.text
    property alias color: label.color
    property alias font: label.font

    implicitHeight: label.implicitHeight
    clip: true

    readonly property real overflow: Math.max(0, label.implicitWidth - width)

    Text {
        id: label
        onTextChanged: root.restart()
    }
    onOverflowChanged: restart()
    Component.onCompleted: restart()

    function restart() {
        label.x = 0
        marquee.stop()
        settle.restart()
    }

    // Lets width and text settle before deciding whether to scroll.
    Timer {
        id: settle
        interval: 100
        onTriggered: if (root.overflow > 0) marquee.restart()
    }

    SequentialAnimation {
        id: marquee
        loops: Animation.Infinite
        PauseAnimation  { duration: 2000 }
        NumberAnimation {
            target: label; property: "x"
            to: -root.overflow
            duration: root.overflow * 22
            easing.type: Easing.Linear
        }
        PauseAnimation  { duration: 1500 }
        NumberAnimation {
            target: label; property: "x"
            to: 0
            duration: root.overflow * 22
            easing.type: Easing.InOutCubic
        }
    }
}
