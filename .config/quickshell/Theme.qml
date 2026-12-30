pragma Singleton
import Quickshell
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

    // Opakes Mantle — Bar, Frame und angedockte Overlays sind EINE Fläche.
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
    readonly property color clockColor: clrSky
    readonly property color wsActiveBg: accent
    readonly property color wsActiveFg: clrCrust

    // ── Overlays & Panels ─────────────────────────────────────────────
    readonly property int   panelRadius:  20       // SidePanel-Ecken
    readonly property int   overlayTop:   44       // Fensterabstand oben
    readonly property color notifBg:      "#1e1e2e"
    readonly property int   notifRadius:  16
    readonly property int   notifTop:     54
    readonly property int   notifRight:   18
    readonly property int   dismissLeft:  304      // SidePanel-Breite + Puffer
    readonly property color searchBg:     "#1e1e2e"
    readonly property int   searchRadius: 20

    // ── Frame & Viewport ──────────────────────────────────────────────
    readonly property int  frameThickness: 10
    readonly property int  viewportRadius: 16
    readonly property int  filletSize:     12    // konkave Flares an Panel-Oberkanten

    // ── Motion ────────────────────────────────────────────────────────
    readonly property int durFast:   200   // Farbe/Opacity
    readonly property int durNormal: 350   // Position/Größe (mit Überschwingen)

    // ── Hyprland-Kopplung ─────────────────────────────────────────────
    // Fenster-Deko passend zur Shell (Gaps machen Platz für den Frame, solider
    // Teal-Border, Rounding harmonisiert mit dem Viewport). Die Werte MÜSSEN zu
    // den Defaults in ~/git/nixos/home/program-configs/linux/hyprland.nix
    // passen. Läuft auch beim Start → selbstheilend.
    // Hyprland 0.57 entfernt das .conf-Format; die NixOS-Config läuft seit der
    // Migration auf Hyprlands Lua-Format. Unter dem Lua-Config-Manager antwortet
    // `hyprctl keyword` nur noch mit "keyword can't work with non-legacy parsers.
    // Use eval." (dispatchKeyword ist auf CONFIG_LEGACY gegated) → stattdessen
    // ein hl.config()-Aufruf durch `hyprctl eval`. Ein einziger Aufruf statt
    // --batch, weil hl.config ohnehin ein verschachteltes Table nimmt.
    // Farben in einfachen Anführungszeichen: Lua-Strings, so bleibt das
    // umschließende QML-String-Literal frei von Escapes.
    readonly property string hyprZen:
        "hl.config({ " +
        "general = { gaps_out = { top = 12, right = 22, bottom = 22, left = 22 }, " +
        "col = { active_border = 'rgb(94e2d5)' } }, " +
        "decoration = { rounding = 12, glow = { enabled = false } } }); " +
        "hl.animation({ leaf = 'borderangle', enabled = false }); " +
        "hl.animation({ leaf = 'glowangle', enabled = false })"

    Process { id: hyprProc }
    function applyHyprland() {
        // true→true wäre ein No-Op und würde den neuen Aufruf verschlucken.
        hyprProc.running = false
        hyprProc.command = ["hyprctl", "eval", hyprZen]
        hyprProc.running = true
    }

    Component.onCompleted: applyHyprland()
}
