import Quickshell.Widgets
import QtQuick
import QtQuick.Effects

IconImage {
    property bool inColor: false

    layer.enabled: !inColor
    // Contrast and brightness lift black to 0.65, so that dark icons stay
    // visible: colorization multiplies the tint by the lightness.
    layer.effect: MultiEffect {
        contrast: -0.65
        brightness: 0.325
        colorization: 1
        colorizationColor: Theme.clrSubtext0
    }
}
