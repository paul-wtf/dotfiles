//@ pragma UseQApplication
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Io
import QtQuick
import qs.status

ShellRoot {
    id: root

    property bool sidePanelOpen:  false
    property bool statsOpen:      false
    property bool musicOpen:      false
    property bool   claudeOpen:    false
    property string usageProvider: "claude"

    readonly property var mainScreen:
        Quickshell.screens.find(s => s.name === "HDMI-A-1") ?? Quickshell.screens[0]

    // Hidden layers still commit, and every commit makes Hyprland present an
    // extra frame, which breaks VRR under a fullscreen game.
    // Not mainBar.screen: the bar emits screenChanged each time it is shown,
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

    Binding { target: Theme; property: "fullscreenActive"; value: root.mainFullscreen }

    // ── Theme-Umschaltung via IPC ───────────────────────────────────────────────
    // qs ipc call theme toggle   /   qs ipc call theme setVariant liquidglass
    IpcHandler {
        target: "theme"
        function toggle(): void { Theme.toggle() }
        function setVariant(name: string): void { Theme.setVariant(name) }
    }

    // qs ipc call overview toggle
    Overview { id: overview }
    IpcHandler {
        target: "overview"
        function toggle(): void { overview.toggle() }
    }

    Bar {
        id: mainBar
        screen: root.mainScreen
        visible: !root.mainHidden
        onClosed: root.mainClosed = true
        onScreenChanged: if (root.mainClosed) Qt.callLater(() => root.mainClosed = false)
        edgeMode: root.edgeScreen !== null && !mainBar.isLaptop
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

    Frame { visible: Theme.zen && !root.mainHidden }

    SidePanel {
        panelOpen: root.sidePanelOpen
        notifServer: notifServer
        dndEnabled: root.dnd
        onCloseRequested: root.sidePanelOpen = false
        onDndToggled: root.dnd = !root.dnd
    }

    NotificationPopup {
        notifServer: notifServer
        barScreen:   mainBar.screen
        // Popups under a fullscreen game would also cost VRR, see mainFullscreen.
        suppressed:  root.dnd || root.mainFullscreen
    }

    Osd {
        screen: mainBar.screen
        trackQuiet: root.dnd || root.mainFullscreen
    }

    readonly property var edgeScreen: Quickshell.screens.find(s => s.name === "DP-3") ?? null
    LazyLoader {
        active: root.edgeScreen !== null
        Dashboard {
            screen: root.edgeScreen
            cpuUsage: mainBar.cpuUsage;  cpuTemp: mainBar.cpuTemp
            cpuClock: mainBar.cpuClock;  cpuPower: mainBar.cpuPower
            gpuUsage: mainBar.gpuUsage;  gpuTemp: mainBar.gpuTemp
            gpuClock: mainBar.gpuClock;  gpuPower: mainBar.gpuPower
            ramUsed:  mainBar.ramUsed
            netDown:  mainBar.netDown;   netUp: mainBar.netUp
            cpuHistory:     mainBar.cpuHistory
            gpuHistory:     mainBar.gpuHistory
            ramHistory:     mainBar.ramHistory
            netDownHistory: mainBar.netDownHistory
            netUpHistory:   mainBar.netUpHistory
            player:        mainBar.activePlayer
            trackLength:   mainBar.trackLength
            dndEnabled: root.dnd
            onDndToggled: root.dnd = !root.dnd
            onOverviewRequested: overview.toggle()
        }
    }

    StatsOverlay {
        visible:        !root.mainHidden
        statsOpen:      root.statsOpen
        panelWidth:     mainBar.centerIslandWidth

        cpuUsage:  mainBar.cpuUsage
        cpuClock:  mainBar.cpuClock
        cpuPower:  mainBar.cpuPower
        cpuTemp:   mainBar.cpuTemp
        ramUsed:   mainBar.ramUsed
        gpuUsage:  mainBar.gpuUsage
        gpuClock:  mainBar.gpuClock
        gpuPower:  mainBar.gpuPower
        gpuTemp:   mainBar.gpuTemp
        gpuVram:   mainBar.gpuVram
        netDown:   mainBar.netDown
        netUp:     mainBar.netUp

        cpuHistory:     mainBar.cpuHistory
        gpuHistory:     mainBar.gpuHistory
        ramHistory:     mainBar.ramHistory
        netDownHistory: mainBar.netDownHistory
        netDownMax:     mainBar.netDownMax
    }

    MusicOverlay {
        visible:       !root.mainHidden
        musicOpen:     root.musicOpen
        islandX:       mainBar.musicIslandX
        islandWidth:   mainBar.musicIslandWidth
        player:        mainBar.activePlayer
        trackPosition: mainBar.trackPosition
        trackLength:   mainBar.trackLength
    }

    ClaudeOverlay {
        visible:         !root.mainHidden
        claudeOpen:      root.claudeOpen
        islandX:         mainBar.claudeIslandX
        islandWidth:     mainBar.claudeIslandWidth
        provider:        root.usageProvider
        onProviderSelected: p => root.usageProvider = p
        claudeLimits:    mainBar.claudeLimits
        claudeFetchedAt: mainBar.claudeFetchedAt
        claudeStale:     mainBar.claudeStale
        agyLimits:       mainBar.agyLimits
        agyFetchedAt:    mainBar.agyFetchedAt
        agyStale:        mainBar.agyStale
        stats:           mainBar.usageStats
    }

    // Klick außerhalb schließt ClaudeOverlay
    PanelWindow {
        screen: mainBar.screen
        anchors { top: true; left: true; right: true; bottom: true }
        margins { top: Theme.overlayTop }
        exclusiveZone: -1
        color: "transparent"
        visible: root.claudeOpen
        MouseArea {
            anchors.fill: parent
            onClicked: root.claudeOpen = false
        }
    }

    // Klick außerhalb schließt MusicOverlay
    PanelWindow {
        screen: mainBar.screen
        anchors { top: true; left: true; right: true; bottom: true }
        margins { top: Theme.overlayTop }
        exclusiveZone: -1
        color: "transparent"
        visible: root.musicOpen
        MouseArea {
            anchors.fill: parent
            onClicked: root.musicOpen = false
        }
    }

    // Klick außerhalb schließt StatsOverlay
    PanelWindow {
        screen: mainBar.screen
        anchors { top: true; left: true; right: true; bottom: true }
        margins { top: Theme.overlayTop }
        exclusiveZone: -1
        color: "transparent"
        visible: root.statsOpen
        MouseArea {
            anchors.fill: parent
            onClicked: root.statsOpen = false
        }
    }

    // Dismiss overlay for SidePanel
    PanelWindow {
        screen: Quickshell.screens[0]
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
        visible: root.sidePanelOpen
        MouseArea {
            anchors.fill: parent
            onClicked: {
                root.sidePanelOpen = false
            }
        }
    }
}
