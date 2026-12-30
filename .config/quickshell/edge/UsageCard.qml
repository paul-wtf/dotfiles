import QtQuick
import QtQuick.Layouts
import qs

EdgeCard {
    id: card

    signal tapped()

    pressed: tap.pressed
    implicitHeight: rows.implicitHeight + 36

    component Row: RowLayout {
        id: row

        property string label
        property string percent
        property real value
        property string severity
        property bool stale

        Layout.fillWidth: true
        spacing: 14
        opacity: stale ? 0.5 : 1

        Text {
            Layout.preferredWidth: 166
            text: row.label
            color: Theme.clrSubtext1
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 8
            radius: 4
            color: Theme.clrSurface1

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, row.value / 100))
                height: parent.height
                radius: 4
                color: row.severity === "normal" ? Theme.accent
                     : row.severity === "warning" ? Theme.clrYellow : Theme.clrRed
            }
        }
        Text {
            Layout.preferredWidth: 42
            horizontalAlignment: Text.AlignRight
            text: row.percent
            color: Theme.clrText
            font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
        }
    }

    ColumnLayout {
        id: rows
        anchors { left: parent.left; right: parent.right; margins: 20; verticalCenter: parent.verticalCenter }
        spacing: 14

        Row {
            label: "Claude · session"
            percent: Usage.claudePercent("Session")
            value: Usage.claudeValue("Session")
            severity: Usage.claudeSeverity("Session")
            stale: Usage.claudeStale
        }
        Row {
            label: "Claude · week"
            percent: Usage.claudePercent("Woche")
            value: Usage.claudeValue("Woche")
            severity: Usage.claudeSeverity("Woche")
            stale: Usage.claudeStale
        }
        Row {
            label: "Antigravity · 5h"
            percent: Usage.agyPercent("5h")
            value: Usage.agyValue("5h")
            severity: Usage.agySeverity("5h")
            stale: Usage.agyStale
        }
        Row {
            label: "Antigravity · week"
            percent: Usage.agyPercent("Woche")
            value: Usage.agyValue("Woche")
            severity: Usage.agySeverity("Woche")
            stale: Usage.agyStale
        }
    }

    MouseArea {
        id: tap
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: card.tapped()
    }
}
