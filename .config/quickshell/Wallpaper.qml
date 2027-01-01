import Quickshell
import Quickshell.Wayland
import QtQuick

// Covers awww's wallpaper with the same picture, its tower windows lit in
// Theme.wallpaperLight.
PanelWindow {
    id: root

    property color accent: Theme.wallpaperLight
    // Rendered but never seen. The sampler lives here and needs a window.
    default property alias sampler: slot.data

    anchors { top: true; left: true; right: true; bottom: true }
    exclusiveZone: -1
    color: "transparent"
    mask: Region {}

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "wallpaper-accent"

    Item {
        id: slot
        opacity: 0
    }

    Image {
        id: picture
        visible: false
        asynchronous: true
        source: Theme.wallpaper ? "file://" + Theme.wallpaper : ""
    }

    ShaderEffect {
        // PreserveAspectCrop by hand: a ShaderEffect ignores its source's fillMode.
        readonly property real zoom:
            Math.max(root.width / picture.implicitWidth, root.height / picture.implicitHeight)
        x: (root.width - width) / 2
        y: (root.height - height) / 2
        width: picture.implicitWidth * zoom
        height: picture.implicitHeight * zoom
        visible: picture.status === Image.Ready
        property var source: picture
        property vector3d accentHsl:
            Qt.vector3d(root.accent.hslHue, root.accent.hslSaturation, root.accent.hslLightness)
        fragmentShader: Qt.resolvedUrl("shaders/wallpaper-accent.frag.qsb")
    }
}
