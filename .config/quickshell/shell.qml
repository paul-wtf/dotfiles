//@ pragma UseQApplication
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.status

ShellRoot {
    id: root

    property bool sidePanelOpen:  false
    property bool statsOpen:      false
    property bool musicOpen:      false
    property bool   claudeOpen:    false
    property string usageProvider: "claude"

    // With a bar the two overlap top left.
    onSidePanelOpenChanged: if (sidePanelOpen) claudeOpen = false
    onClaudeOpenChanged:    if (claudeOpen) sidePanelOpen = false

    readonly property var mainScreen:
        Quickshell.screens.find(s => s.name === "HDMI-A-1")
            ?? Quickshell.screens.find(s => s !== edgeScreen) ?? Quickshell.screens[0]

    function focusMain() {
        Hyprland.dispatch("hl.dsp.focus({ monitor = \"" + mainScreen.name + "\" })")
    }

    // A workspace name may hold any character.
    function luaString(s) {
        return "\"" + s.replace(/\\/g, "\\\\").replace(/"/g, "\\\"")
            .replace(/\n/g, "\\n").replace(/\r/g, "\\r") + "\""
    }

    // Hidden layers still commit, and every commit makes Hyprland present an
    // extra frame, which breaks VRR under a fullscreen game.
    // Not a window's screen: a window emits screenChanged each time it is shown,
    // which would re-trigger this binding through visible.
    readonly property bool mainFullscreen:
        Hyprland.monitorFor(mainScreen)?.activeWorkspace?.hasFullscreen ?? false

    // Hyprland closes the layers of an output that disconnects (the AW3225QF
    // drops off HDMI on every DPMS wake), and Quickshell keeps a closed window
    // hidden until its visible binding changes value.
    property bool mainClosed: false
    readonly property bool mainHidden: mainFullscreen || mainClosed

    // ── Notifications ───────────────────────────────────────────────────────────
    // Einziger Server (besitzt org.freedesktop.Notifications). Eingehende
    // Notifications müssen explizit getrackt werden, sonst werden sie sofort
    // verworfen. trackedNotifications speist SidePanel-Verlauf + Popups.
    NotificationServer {
        id: notifServer
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        actionsSupported: true
        // Tidal's "now playing" notifications are dropped; the OSD shows track changes.
        onNotification: (notification) => {
            notification.tracked = !/tidal/i.test(notification.appName + " " + notification.desktopEntry)
        }
    }

    property bool dnd: false

    // qs ipc call notifications toggleDnd
    IpcHandler {
        target: "notifications"
        function toggleDnd(): void { root.dnd = !root.dnd }
        function setDnd(on: bool): void { root.dnd = on }
    }

    // qs ipc call awake toggle   /   qs ipc call awake forMinutes 90
    IpcHandler {
        target: "awake"
        function toggle(): void { Awake.toggle() }
        function forMinutes(n: int): void { Awake.forMinutes(n) }
    }

    // qs ipc call overview toggle
    Overview { id: overview }
    IpcHandler {
        target: "overview"
        function toggle(): void { overview.toggle() }
    }

    readonly property var edgeScreen: Quickshell.screens.find(s => s.name === "DP-3") ?? null
    readonly property bool edgeMode: edgeScreen !== null && !Host.isLaptop
    // Their overlays go with the bar and would reopen with it.
    onEdgeModeChanged: if (edgeMode) statsOpen = musicOpen = false
    Binding { target: StatusPolling; property: "enabled"; value: root.edgeMode }
    Binding { target: Theme; property: "edgeMode"; value: root.edgeMode }
    Binding { target: Theme; property: "mainFullscreen"; value: root.mainFullscreen }
    Binding {
        target: Theme
        property: "framedMonitor"
        value: root.edgeMode && !root.mainHidden ? root.mainScreen.name : ""
    }

    // With the Edge as bar, the main monitor has no bar and nothing that docks to it.
    readonly property var mainBar: barLoader.item?.bar ?? null
    LazyLoader {
        id: barLoader
        active: !root.edgeMode

        Scope {
            property alias bar: barWindow

            Bar {
                id: barWindow
                screen: root.mainScreen
                visible: !root.mainHidden
                onPanelToggled: root.sidePanelOpen = !root.sidePanelOpen
                onStatsToggled: root.statsOpen     = !root.statsOpen
                onMusicToggled: root.musicOpen     = !root.musicOpen
                onClaudeToggled: provider => {
                    if (root.claudeOpen && root.usageProvider === provider) {
                        root.claudeOpen = false
                    } else {
                        root.usageProvider = provider
                        root.claudeOpen = true
                    }
                }
            }

            StatsOverlay {
                screen:     root.mainScreen
                visible:    !root.mainHidden
                statsOpen:  root.statsOpen
                panelWidth: barWindow.centerIslandWidth
            }

            MusicOverlay {
                screen:        root.mainScreen
                visible:       !root.mainHidden
                musicOpen:     root.musicOpen
                islandX:       barWindow.musicIslandX
                islandWidth:   barWindow.musicIslandWidth
                player:        barWindow.activePlayer
                trackPosition: barWindow.trackPosition
                trackLength:   barWindow.trackLength
            }

            // Klick außerhalb schließt MusicOverlay
            PanelWindow {
                screen: root.mainScreen
                anchors { top: true; left: true; right: true; bottom: true }
                margins { top: Theme.topInset }
                exclusiveZone: -1
                color: "transparent"
                visible: root.musicOpen && !root.mainHidden
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.musicOpen = false
                }
            }

            // Klick außerhalb schließt StatsOverlay
            PanelWindow {
                screen: root.mainScreen
                anchors { top: true; left: true; right: true; bottom: true }
                margins { top: Theme.topInset }
                exclusiveZone: -1
                color: "transparent"
                visible: root.statsOpen && !root.mainHidden
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.statsOpen = false
                }
            }
        }
    }

    // Rather not the main monitor, whose layers are hidden under a fullscreen game.
    readonly property var samplerScreen:
        Quickshell.screens.find(s => s !== mainScreen && s !== edgeScreen) ?? mainScreen

    LazyLoader {
        active: Theme.coverAccent

        // Rendered but never seen: the sampler needs a window.
        PanelWindow {
            screen: root.samplerScreen
            visible: root.samplerScreen !== root.mainScreen || !root.mainHidden
            implicitWidth: 24
            implicitHeight: 24
            exclusiveZone: -1
            color: "transparent"
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Bottom

            AccentSampler { opacity: 0 }
        }
    }

    Frame {
        screen: root.mainScreen
        visible: !root.mainHidden
        onClosed: root.mainClosed = true
        onScreenChanged: if (root.mainClosed) Qt.callLater(() => root.mainClosed = false)
    }

    SidePanel {
        screen: root.mainScreen
        suppressed: root.mainHidden
        panelOpen: root.sidePanelOpen
        notifServer: notifServer
        dndEnabled: root.dnd
        onCloseRequested: root.sidePanelOpen = false
        onDndToggled: root.dnd = !root.dnd
    }

    NotificationPopup {
        notifServer: notifServer
        barScreen:   root.mainScreen
        // Popups under a fullscreen game would also cost VRR, see mainFullscreen.
        suppressed:  root.dnd || root.mainFullscreen
    }

    Osd {
        screen: root.mainScreen
        trackQuiet: root.dnd || root.mainFullscreen
    }

    // Not set by the dashboard itself: on a quick replug the old one is
    // destroyed after the new one exists.
    Binding { target: CoverAccent; property: "driven"; value: dashboardLoader.item !== null }
    LazyLoader {
        id: dashboardLoader
        active: root.edgeScreen !== null
        Dashboard {
            screen: root.edgeScreen
            player: MediaPlayers.active
            dndEnabled: root.dnd
            onDndToggled: root.dnd = !root.dnd
            // focusMain() is not reflected in focusedMonitor yet when toggle() reads it.
            onOverviewRequested: {
                root.focusMain()
                overview.toggle(Hyprland.monitorFor(root.mainScreen))
            }
            // Opened unseen, the overlay or the panel would pop up when the game ends.
            onClaudeRequested: if (!root.mainHidden) root.claudeOpen = !root.claudeOpen
            onPanelRequested: if (!root.mainHidden) root.sidePanelOpen = !root.sidePanelOpen
            // Launcher, power menu and special workspace open on the focused monitor.
            onSearchRequested: {
                root.focusMain()
                Theme.aimRofi(root.mainScreen.name)
                Quickshell.execDetached(["launcher"])
            }
            onPowerRequested: {
                root.focusMain()
                Theme.aimRofi(root.mainScreen.name)
                Quickshell.execDetached(["/bin/sh",
                    Qt.resolvedUrl("scripts/powermenu.sh").toString().replace("file://", "")])
            }
            onSpecialRequested: name => {
                root.focusMain()
                Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + root.luaString(name) + ")")
            }
            onMainFocusRequested: root.focusMain()
        }
    }

    ClaudeOverlay {
        screen:          root.mainScreen
        visible:         !root.mainHidden
        claudeOpen:      root.claudeOpen
        centred:         root.mainBar === null
        islandX:         root.mainBar?.claudeIslandX ?? 0
        islandWidth:     root.mainBar?.claudeIslandWidth ?? 200
        provider:        root.usageProvider
        onProviderSelected: p => root.usageProvider = p
    }

    // Klick außerhalb schließt ClaudeOverlay
    PanelWindow {
        screen: root.mainScreen
        anchors { top: true; left: true; right: true; bottom: true }
        margins { top: Theme.topInset }
        exclusiveZone: -1
        color: "transparent"
        visible: root.claudeOpen && !root.mainHidden
        MouseArea {
            anchors.fill: parent
            onClicked: root.claudeOpen = false
        }
    }

    // Dismiss overlay for SidePanel
    PanelWindow {
        screen: root.mainScreen
        anchors {
            top: true
            left: true
            right: true
            bottom: true
        }
        margins {
            left: Theme.dismissLeft
        }
        exclusiveZone: -1
        color: "transparent"
        visible: root.sidePanelOpen && !root.mainHidden
        MouseArea {
            anchors.fill: parent
            onClicked: {
                root.sidePanelOpen = false
            }
        }
    }
}
