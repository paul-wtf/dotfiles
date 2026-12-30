import Quickshell
import Quickshell.Hyprland
import QtQuick
import qs

Item {
    id: map

    property bool overBackdrop: false
    property bool live: true

    signal specialRequested(string name)
    signal mainFocusRequested()

    readonly property int gap: 12
    readonly property int pillHeight: 32

    // Positions and sizes come from the screens: like the windows they are in
    // layout coordinates, and they follow a change of scale or rotation, for
    // which Hyprland sends no event.
    readonly property var screens: [...Quickshell.screens]
        .filter(s => Hyprland.monitors.values.some(m => m?.name === s.name))
        .sort((a, b) => a.y - b.y || a.x - b.x)
    readonly property var specials: Hyprland.workspaces.values
        .filter(w => w && w.name.startsWith("special:")
                  && Hyprland.toplevels.values.some(t => t?.workspace === w))
        .sort((a, b) => a.name.localeCompare(b.name))

    readonly property real factor: {
        const widest = Math.max(1, ...screens.map(s => s.width))
        const stacked = Math.max(1, screens.reduce((sum, s) => sum + s.height, 0))
        // The pills' row is always reserved, so the map keeps its size.
        return Math.min(width / widest, (height - gap * screens.length - pillHeight) / stacked)
    }

    readonly property var refreshEvents: ["openwindow", "closewindow", "movewindow", "fullscreen",
                                          "changefloatingmode", "workspace", "focusedmon",
                                          "moveworkspace"]
    Connections {
        target: Hyprland
        enabled: map.live
        function onRawEvent(event) {
            if (event.name === "moveworkspace") settle.monitorsToo = true
            if (map.refreshEvents.includes(event.name) && !settle.running) settle.start()
        }
    }
    // Quickshell drops a refresh while another is under way, so one per burst,
    // late enough to see the event's effect.
    Timer {
        id: settle
        // No event names the workspace that takes the place of one moved away.
        property bool monitorsToo: false
        interval: 60
        onTriggered: {
            Hyprland.refreshToplevels()
            if (monitorsToo) Hyprland.refreshMonitors()
            monitorsToo = false
        }
    }
    // Resizes send no event.
    Timer {
        interval: 2000
        repeat: true
        running: map.live
        triggeredOnStart: true
        onTriggered: Hyprland.refreshToplevels()
    }

    Column {
        anchors.centerIn: parent
        spacing: map.gap

        Repeater {
            model: ScriptModel { values: map.screens }

            Rectangle {
                id: screenBox

                required property ShellScreen modelData
                readonly property HyprlandMonitor monitor: Hyprland.monitors.values.find(m => m?.name === modelData?.name) ?? null
                readonly property bool own: modelData?.name === map.QsWindow.window?.screen?.name
                readonly property real layoutWidth: Math.max(1, modelData?.width ?? 1)
                readonly property real layoutHeight: Math.max(1, modelData?.height ?? 1)
                readonly property var workspaces: Hyprland.workspaces.values
                    .filter(w => w && w.id > 0 && monitor && w.monitor === monitor)
                    .sort((a, b) => a.id - b.id)

                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.floor(layoutWidth * map.factor)
                height: Math.floor(layoutHeight * map.factor)
                radius: 10
                color: map.overBackdrop ? Qt.rgba(0, 0, 0, 0.32) : Theme.clrCrust

                Flickable {
                    id: row

                    readonly property int count: screenBox.workspaces.length
                    readonly property int shownIndex: screenBox.workspaces.indexOf(screenBox.monitor?.activeWorkspace)
                    readonly property real share: Math.max(28, (width - tiles.spacing * (count - 1)) / (count + 2))

                    anchors { fill: parent; margins: 6 }
                    contentWidth: share * (count + 2) + tiles.spacing * (count - 1)
                    interactive: contentWidth > width + 1
                    boundsBehavior: Flickable.StopAtBounds
                    clip: interactive

                    onShownIndexChanged: Qt.callLater(reveal)
                    onContentWidthChanged: Qt.callLater(reveal)
                    function reveal() {
                        if (moving) return
                        const left = shownIndex * (share + tiles.spacing)
                        const x = Math.max(left + 3 * share - width, Math.min(contentX, left))
                        contentX = Math.max(0, Math.min(x, contentWidth - width))
                    }

                    Row {
                        id: tiles
                        height: parent.height
                        spacing: 6

                        Repeater {
                            model: ScriptModel { values: screenBox.workspaces }

                            Rectangle {
                                id: tile

                                required property HyprlandWorkspace modelData
                                readonly property bool shown: screenBox.monitor?.activeWorkspace === modelData
                                readonly property bool inert: shown && screenBox.own
                                readonly property real zoom: Math.min(width / screenBox.layoutWidth, height / screenBox.layoutHeight)
                                readonly property real screenWidth: screenBox.layoutWidth * zoom
                                readonly property real screenHeight: screenBox.layoutHeight * zoom
                                readonly property var windows: shown
                                    ? Hyprland.toplevels.values.filter(t => t && t.workspace === modelData) : []

                                width: row.share * (shown ? 3 : 1)
                                height: tiles.height
                                radius: 6
                                color: tap.pressed && !inert ? Theme.clrSurface1
                                     : shown ? Theme.clrSurface0 : Qt.alpha(Theme.clrSurface0, 0.35)

                                Text {
                                    anchors.centerIn: parent
                                    visible: tile.windows.length === 0
                                    text: tile.modelData?.id ?? ""
                                    color: Theme.clrSubtext0
                                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
                                }

                                Repeater {
                                    model: ScriptModel { values: tile.windows }

                                    Rectangle {
                                        required property HyprlandToplevel modelData
                                        // Empty until the first refresh after the window opened.
                                        readonly property var ipc: modelData?.lastIpcObject ?? {}
                                        readonly property bool fullscreen: ipc.fullscreen === 2
                                        // The last active window stays active on an empty workspace.
                                        // Quickshell knows none until the first focus change.
                                        readonly property bool current: (tile.modelData?.focused ?? false)
                                            && (Hyprland.activeToplevel ? Hyprland.activeToplevel === modelData
                                                                        : ipc.focusHistoryID === 0)
                                        readonly property rect area: {
                                            if (fullscreen) return Qt.rect(0, 0, tile.width, tile.height)
                                            if (!ipc.at || !ipc.size) return Qt.rect(0, 0, 0, 0)
                                            const left = (ipc.at[0] - (screenBox.modelData?.x ?? 0)) * tile.zoom
                                            const top = (ipc.at[1] - (screenBox.modelData?.y ?? 0)) * tile.zoom
                                            const x1 = Math.max(0, left)
                                            const y1 = Math.max(0, top)
                                            // Hyprland reports negative sizes on an overfull workspace.
                                            const x2 = Math.min(tile.screenWidth, left + Math.max(4, ipc.size[0] * tile.zoom))
                                            const y2 = Math.min(tile.screenHeight, top + Math.max(4, ipc.size[1] * tile.zoom))
                                            if (x2 <= x1 || y2 <= y1) return Qt.rect(0, 0, 0, 0)
                                            const w = Math.max(4, x2 - x1)
                                            const h = Math.max(4, y2 - y1)
                                            return Qt.rect((tile.width - tile.screenWidth) / 2 + Math.min(x1, tile.screenWidth - w),
                                                           (tile.height - tile.screenHeight) / 2 + Math.min(y1, tile.screenHeight - h),
                                                           w, h)
                                        }

                                        visible: area.width > 0 && !ipc.hidden
                                        x: area.x
                                        y: area.y
                                        // Members of a group share one place and are not reported as hidden.
                                        z: (fullscreen ? 2 : ipc.floating ? 1 : 0) + (current ? 0.5 : 0)
                                        width: area.width
                                        height: area.height
                                        radius: fullscreen ? tile.radius : 4
                                        color: current ? Theme.accent : Theme.clrSurface1
                                        // The real gaps are under a pixel here.
                                        border.width: Math.min(width, height) > 6 ? 1 : 0
                                        border.color: Theme.clrCrust
                                    }
                                }

                                MouseArea {
                                    id: tap
                                    anchors.fill: parent
                                    cursorShape: tile.inert ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    // With binds:workspace_back_and_forth, focusing the current
                                    // workspace would leave it.
                                    onClicked: {
                                        if (!tile.shown) {
                                            Hyprland.dispatch("hl.dsp.focus({ workspace = " + tile.modelData.id + " })")
                                            if (screenBox.own) map.mainFocusRequested()
                                        } else if (!screenBox.own) {
                                            Hyprland.dispatch("hl.dsp.focus({ monitor = \"" + screenBox.modelData.name + "\" })")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    // Not monitor.focused: Quickshell leaves it false for monitors
                    // that were there before the shell.
                    visible: screenBox.monitor !== null && Hyprland.focusedMonitor === screenBox.monitor
                    radius: screenBox.radius
                    color: "transparent"
                    border { width: 2; color: Theme.accent }
                }
            }
        }

        Flickable {
            width: map.width
            height: map.pillHeight
            contentWidth: pills.width
            interactive: contentWidth > width
            boundsBehavior: Flickable.StopAtBounds
            clip: interactive

            Row {
                id: pills
                x: Math.max(0, (map.width - width) / 2)
                spacing: 8

                Repeater {
                    model: ScriptModel { values: map.specials }

                    EdgeCard {
                        id: pill

                        required property HyprlandWorkspace modelData
                        readonly property string label: (modelData?.name ?? "").slice("special:".length)

                        width: pillText.implicitWidth + 32
                        height: map.pillHeight
                        radius: height / 2
                        overBackdrop: map.overBackdrop
                        pressed: pillTap.pressed

                        Text {
                            id: pillText
                            anchors.centerIn: parent
                            text: pill.label
                            color: Theme.clrText
                            font { family: "JetBrainsMono Nerd Font"; pixelSize: 15 }
                        }
                        MouseArea {
                            id: pillTap
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: map.specialRequested(pill.label)
                        }
                    }
                }
            }
        }
    }
}
