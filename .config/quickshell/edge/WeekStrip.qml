import QtQuick
import QtQuick.Layouts
import qs

RowLayout {
    id: strip

    property date now
    property bool overBackdrop: false

    readonly property int todayIndex: (now.getDay() + 6) % 7

    spacing: 8

    Repeater {
        model: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

        EdgeCard {
            id: cell

            required property string modelData
            required property int index
            readonly property bool today: index === strip.todayIndex

            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            overBackdrop: strip.overBackdrop

            Rectangle {
                anchors.fill: parent
                visible: cell.today
                radius: cell.radius
                color: Theme.accent
            }
            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: cell.modelData
                    color: cell.today ? Theme.clrCrust : Theme.clrSubtext0
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 13; bold: true }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: new Date(strip.now.getFullYear(), strip.now.getMonth(),
                                   strip.now.getDate() - strip.todayIndex + cell.index).getDate()
                    color: cell.today ? Theme.clrCrust : Theme.clrText
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 20; bold: cell.today }
                }
            }
        }
    }
}
