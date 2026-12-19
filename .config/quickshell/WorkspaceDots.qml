import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

Row {
    id: dots

    readonly property var monitorOrder: ["HDMI-A-1", "DP-3", "DP-2"]
    readonly property var monitorLabels: ({ "HDMI-A-1": "MAIN", "DP-3": "EDGE" })

    property var ruleIds: ({})

    readonly property var groups: {
        const byMonitor = {}
        const add = (monitor, id) => {
            if (!monitor || !(id >= 1)) return
            if (!byMonitor[monitor]) byMonitor[monitor] = []
            if (byMonitor[monitor].indexOf(id) === -1) byMonitor[monitor].push(id)
        }
        for (const monitor in ruleIds)
            for (const id of ruleIds[monitor]) add(monitor, id)
        for (const w of Hyprland.workspaces.values)
            add(w.monitor ? w.monitor.name : "", w.id)

        const names = Object.keys(byMonitor)
        const rank = n => monitorOrder.indexOf(n) === -1 ? monitorOrder.length : monitorOrder.indexOf(n)
        names.sort((a, b) => rank(a) - rank(b) || (a < b ? -1 : a > b ? 1 : 0))
        return names.map(n => ({
            name: n,
            label: monitorLabels[n] || n,
            ids: byMonitor[n].sort((a, b) => a - b)
        }))
    }

    spacing: 12

    Process {
        command: ["hyprctl", "workspacerules", "-j"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const found = {}
                try {
                    for (const r of JSON.parse(text)) {
                        if (!r.monitor || !/^\d+$/.test(r.workspaceString)) continue
                        if (!found[r.monitor]) found[r.monitor] = []
                        found[r.monitor].push(parseInt(r.workspaceString))
                    }
                } catch (e) {
                    return
                }
                dots.ruleIds = found
            }
        }
    }

    Repeater {
        model: dots.groups

        delegate: Item {
            id: group
            required property var modelData
            implicitWidth: Math.max(groupLabel.implicitWidth, dotRow.implicitWidth)
            implicitHeight: groupLabel.implicitHeight + 2 + dotRow.implicitHeight
            width: implicitWidth
            height: implicitHeight

            Text {
                id: groupLabel
                x: (group.width - width) / 2
                text: group.modelData.label
                color: Theme.clrSubtext0
                opacity: 0.6
                font { family: "JetBrainsMono Nerd Font"; pixelSize: 8; letterSpacing: 0.8 }
            }

            Row {
                id: dotRow
                x: (group.width - width) / 2
                y: groupLabel.height + 2
                spacing: 5

                Repeater {
                    model: group.modelData.ids

                    delegate: Item {
                        id: cell
                        required property int modelData
                        readonly property var ws: {
                            for (const w of Hyprland.workspaces.values)
                                if (w.id === modelData) return w
                            return null
                        }
                        readonly property bool focused: Hyprland.focusedWorkspace !== null
                                                        && Hyprland.focusedWorkspace.id === modelData
                        readonly property bool occupied: ws !== null && ws.toplevels.values.length > 0

                        width: focused ? 22 : 8
                        height: 14
                        Behavior on width { NumberAnimation { duration: Theme.durFast; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 8
                            radius: 4
                            color: cell.focused ? Theme.accent
                                 : cell.occupied ? Theme.clrSubtext0
                                 : Theme.clrSurface1
                            Behavior on color { ColorAnimation { duration: Theme.durFast } }
                        }

                        MouseArea {
                            anchors { fill: parent; margins: -2 }
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + cell.modelData + " })")
                        }
                    }
                }
            }
        }
    }
}
