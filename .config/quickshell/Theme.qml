pragma Singleton
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string stateDir:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell"

    Process { command: ["mkdir", "-p", root.stateDir]; running: true }

    // ~/.config/quickshell is a symlink into the dotfiles store path, and
    // wallpapers/ sits two levels above the real directory. A url would drop
    // the ".." before the symlink is followed.
    property string wallpaper: ""
    Process {
        command: ["readlink", "-f", Quickshell.shellDir + "/../../wallpapers/firewatch-zen.png"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.wallpaper = text.trim()
                root.applyWallpaper()
            }
        }
    }

    Process { id: wallProc }
    function applyWallpaper() {
        wallProc.running = false
        // hyprlock reads the current image through the wallpaper.png symlink.
        wallProc.command = ["/bin/sh", "-c",
            'for _ in $(seq 100); do awww query >/dev/null 2>&1 && break; sleep 0.1; done; ' +
            'awww img -t none "$1" && ' +
            'mkdir -p "$HOME/.local/state/quickshell" && ' +
            'ln -sfn "$1" "$HOME/.local/state/quickshell/wallpaper.png"',
            "sh", root.wallpaper]
        wallProc.running = true
    }

    // Opaque Mantle: with a bar, bar, frame and docked overlays are one surface.
    readonly property color panelBg:     "#181825"
    readonly property color panelBgDeep: "#181825"
    readonly property int   radius:      20
    // Oberer Farbstopp des Audio-Visualizer-Gradienten (heller Sky-Highlight).
    readonly property color vizBarTop:   "#c8eef5"

    // ── Semantische Palette (Namen wie im Altcode) ───────────────────
    readonly property color clrCrust:    "#11111b"
    readonly property color clrBase:     "#1e1e2e"

    readonly property color clrSurface0: "#313244"
    readonly property color clrSurface1: "#45475a"
    readonly property color clrText:     "#cdd6f4"
    readonly property color clrSubtext0: "#a6adc8"
    readonly property color clrSubtext1: "#bac2de"
    readonly property color clrBlue:     "#89b4fa"

    readonly property color clrGreen:    "#a6e3a1"
    readonly property color clrYellow:   "#f9e2af"
    readonly property color clrPeach:    "#fab387"
    readonly property color clrRed:      "#f38ba8"
    readonly property color clrTeal:     "#94e2d5"
    readonly property color clrSky:      "#89dceb"
    readonly property color clrSapphire: "#74c7ec"
    readonly property color clrMauve:    "#cba6f7"
    readonly property color clrPink:     "#f5c2e7"
    // Under a pressed control on the cover backdrop or on no card at all.
    readonly property color clrPressed:  Qt.rgba(1, 1, 1, 0.12)

    // ── Accent ────────────────────────────────────────────────────────
    readonly property color  accentTarget: CoverAccent.valid ? CoverAccent.color : clrTeal
    readonly property string accentHex:    CoverAccent.valid ? CoverAccent.hex : String(clrTeal).slice(1)
    property color accent: accentTarget
    Behavior on accent { ColorAnimation { duration: 1500; easing.type: Easing.InOutQuad } }

    // For programs outside the shell, which take a colour once instead of
    // following the animation.
    signal accentSettled()
    onAccentTargetChanged: settle.restart()
    Timer { id: settle; interval: 250; running: true; onTriggered: root.accentSettled() }

    // ── Bar ───────────────────────────────────────────────────────────
    // Die Bar SELBST ist die Fläche (Mantle, volle Breite, keine Margins);
    // die Inseln sind unsichtbare Layout-Container.
    readonly property color barBg:     "#181825"
    readonly property int   barHeight: 44

    // Set by shell.qml: the Edge takes over from the bar.
    property bool edgeMode: false

    // ── Farbdisziplin ─────────────────────────────────────────────────
    // Icons im Akzent, Uhr sky, kritisches rot — sonst nichts.
    readonly property color statIcon: accent
    function toneColor(tone) {
        switch (tone) {
        case "alert":  return clrRed
        case "warn":   return clrPeach
        case "info":   return clrBlue
        case "system": return clrMauve
        default:       return accent
        }
    }
    function lightColor(tone) {
        return tone === "neutral" ? clrSubtext0 : toneColor(tone)
    }
    readonly property color clockColor: clrSky
    readonly property color wsActiveBg: accent
    readonly property color wsActiveFg: clrCrust

    // ── Overlays & Panels ─────────────────────────────────────────────
    readonly property int   panelRadius:  20       // SidePanel-Ecken
    readonly property color notifBg:      "#1e1e2e"
    readonly property int   notifRadius:  16
    readonly property int   notifTop:     topInset + 10
    readonly property int   notifRight:   18
    readonly property int   dismissLeft:  sheetInset + 304   // SidePanel-Breite + Puffer
    readonly property color searchBg:     "#1e1e2e"
    readonly property int   searchRadius: 20

    readonly property bool  sheetMode:  edgeMode
    // QML reads eight digits as #AARRGGBB.
    readonly property color sheetBg:    "#eb181825"
    readonly property int   sheetInset: sheetMode ? frameThickness : 0

    // ── Frame & Viewport ──────────────────────────────────────────────
    readonly property int  frameThickness: 10
    readonly property int  viewportRadius: 16
    readonly property int  filletSize:     12    // konkave Flares an Panel-Oberkanten
    // Black in edge mode: on the OLED those pixels are off.
    readonly property color frameBg: edgeMode ? "#000000" : panelBg
    readonly property int  topInset:       edgeMode ? frameThickness : barHeight

    // ── Motion ────────────────────────────────────────────────────────
    readonly property int durFast:   200   // Farbe/Opacity
    readonly property int durNormal: 350   // Position/Größe (mit Überschwingen)

    // ── Hyprland ──────────────────────────────────────────────────────
    // The defaults in ~/git/nixos/home/program-configs/linux/hyprland.nix have
    // to match. `eval` because `hyprctl keyword` refuses a Lua config.
    readonly property int gapTop: edgeMode ? 16 : 6
    property string gapsSent: ""
    property string borderSent: ""

    // Set by shell.qml. Every push makes Hyprland draw a frame on all monitors,
    // which would land in the middle of a fullscreen game.
    property bool mainFullscreen: false
    onMainFullscreenChanged: applyHyprland()

    Process {
        id: hyprProc
        onRunningChanged: if (!running) root.applyHyprland()
    }
    function applyHyprland() {
        if (mainFullscreen || hyprProc.running) return
        const gaps = "gaps_out = { top = " + gapTop + ", right = 16, bottom = 16, left = 16 }"
        const border = "col = { active_border = 'rgb(" + accentHex + ")' }"
        const changed = []
        if (gaps !== gapsSent) changed.push(gaps)
        if (border !== borderSent) changed.push(border)
        if (changed.length === 0) return
        gapsSent = gaps
        borderSent = border
        hyprProc.command = ["hyprctl", "eval", "hl.config({ general = { " + changed.join(", ") + " } })"]
        hyprProc.running = true
    }

    onAccentSettled: {
        applyHyprland()
        writeLive(focusFramed)
    }
    // Later: gapTop has not followed edgeMode yet when this handler runs.
    onEdgeModeChanged: Qt.callLater(applyHyprland)

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "configreloaded") return
            root.gapsSent = root.borderSent = ""
            root.applyHyprland()
        }
    }

    // ── rofi & hyprlock ───────────────────────────────────────────────
    // Both read their colours from a file when they start.

    // Set by shell.qml: the monitor that shows the frame's top side, "" for none.
    property string framedMonitor: ""
    readonly property bool focusFramed: Hyprland.focusedMonitor?.name === framedMonitor
    onFocusFramedChanged: writeLive(focusFramed)

    // An unchanged string raises no change signal, so no file is written twice.
    property string rofiLive: ""
    property string hyprlockLive: ""
    FileView { id: rofiFile; path: root.stateDir + "/rofi-live.rasi"; preload: false }
    FileView { id: hyprlockFile; path: root.stateDir + "/accent-hyprlock.conf"; preload: false }
    onRofiLiveChanged: rofiFile.setText(rofiLive)
    onHyprlockLiveChanged: hyprlockFile.setText(hyprlockLive)

    function writeLive(framed) {
        // The frame reserves no space. The bar does, and rofi keeps clear of it itself.
        const offset = framed ? frameThickness : 0
        rofiLive = "* { accent: #" + accentHex + "; selected-bg: #" + accentHex + "24; }\n" +
            "element-text { highlight: bold #" + accentHex + "; }\n" +
            "window { y-offset: " + offset + "px; }\n"
        hyprlockLive = "$accent = rgb(" + accentHex + ")\n"
    }

    // A rofi started right after the shell moves the focus would read the file
    // before the focus event has reached Quickshell.
    function aimRofi(monitor) {
        writeLive(monitor === framedMonitor)
        rofiFile.waitForJob()
    }
}
