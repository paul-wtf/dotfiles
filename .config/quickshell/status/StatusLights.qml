import QtQuick
import qs

Item {
    id: root

    property bool suppressed: false

    readonly property int spacing: 8
    readonly property var lit: StatusSources.all.filter(s => s.active)
    readonly property int activeCount: lit.length
    readonly property int segmentWidth: Math.max(1, Math.min(44,
        Math.floor((width - 2 * 200 - spacing * (activeCount - 1)) / Math.max(1, activeCount))))

    readonly property int rowX: Math.round((width - activeCount * (segmentWidth + spacing) + spacing) / 2)

    // The frame takes pointer input only here; everything else stays click-through.
    readonly property Item hoverZone: zone
    property StatusSource peeked: null

    property StatusSource current: null
    readonly property real currentCentre:
        rowX + lit.indexOf(current) * (segmentWidth + spacing) + segmentWidth / 2
    property bool open: false
    property string icon: ""
    property string text: ""
    property string tone: "neutral"
    property real centre: 0
    readonly property color tint: Theme.lightColor(tone)

    function show(source: StatusSource) {
        if (suppressed || peeked || !StatusSources.settled || !source.ready) return
        current = source
        Qt.callLater(sync)
        if (source.brief) hold.stop()
        else hold.restart()
        if (!open) {
            open = true
            slide.to = 0
            slide.restart()
        }
    }

    function peek(source: StatusSource) {
        if (suppressed) return
        leave.stop()
        peeked = source
        current = source
        Qt.callLater(sync)
        hold.stop()
        if (!open) {
            open = true
            slide.to = 0
            slide.restart()
        }
    }

    function retract() {
        peeked = null
        hold.stop()
        open = false
        slide.to = -label.height
        slide.restart()
    }

    // Always through callLater: a source's text can change before its active
    // does, and would leave an empty or stale label behind.
    function sync() {
        if (!current?.active) return
        icon = current.icon
        text = current.text
        tone = current.tone
        centre = currentCentre
    }

    onCurrentCentreChanged: Qt.callLater(sync)

    onSuppressedChanged: {
        if (!suppressed) return
        hold.stop()
        leave.stop()
        slide.stop()
        open = false
        peeked = null
        current = null
        label.y = -label.height
    }

    Connections {
        target: root.current
        function onIconChanged() { Qt.callLater(root.sync) }
        function onTextChanged() { Qt.callLater(root.sync) }
        function onActiveChanged() { if (!root.current.active) root.retract() }
    }

    // Moving from one light to the next must not close the label in between.
    Timer {
        id: leave
        interval: 150
        onTriggered: root.retract()
    }

    Timer {
        id: hold
        interval: Theme.durNormal + 4000
        onTriggered: root.retract()
    }

    NumberAnimation {
        id: slide
        target: label
        property: "y"
        duration: Theme.durNormal
        // No overshoot: it would pull the flares off the frame.
        easing.type: Easing.OutCubic
        onFinished: if (!root.open) root.current = null
    }

    Row {
        x: root.rowX
        y: (Theme.frameThickness - 4) / 2
        spacing: root.spacing

        Repeater {
            model: StatusSources.all

            Rectangle {
                id: light
                required property StatusSource modelData
                visible: modelData.active
                width: root.segmentWidth
                height: 4
                radius: 2
                color: Theme.lightColor(modelData.tone)

                Connections {
                    target: light.modelData
                    function onActiveChanged() { if (light.modelData.active) root.show(light.modelData) }
                }
            }
        }
    }

    Item {
        id: zone
        x: root.rowX - root.spacing / 2
        width: root.activeCount > 0 ? root.activeCount * (root.segmentWidth + root.spacing) : 0
        height: Theme.frameThickness

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            function point() {
                const i = Math.floor(mouseX / (root.segmentWidth + root.spacing))
                const source = root.lit[Math.max(0, Math.min(root.activeCount - 1, i))]
                if (source && source !== root.peeked) root.peek(source)
                else leave.stop()
            }
            onEntered: point()
            onPositionChanged: point()
            onPressed: point()
            onExited: leave.restart()
        }
    }

    Item {
        y: Theme.frameThickness
        width: parent.width
        // Room for the surface's stretch while it opens.
        height: label.height + 2
        clip: true
        visible: label.y > -label.height

        Item {
            id: label
            readonly property int inset: Theme.frameThickness + Theme.viewportRadius + Theme.filletSize
            x: Math.max(inset, Math.min(parent.width - inset - width, Math.round(root.centre - width / 2)))
            y: -height
            width: 2 * Math.ceil((content.implicitWidth + 28) / 2)
            height: 30

            ZenPanelSurface {
                targetWidth: label.width
                panelHeight: label.height
                open: root.open
                opacity: 1
                fillColor: "#000000"
            }

            Row {
                id: content
                anchors.centerIn: parent
                spacing: 6

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.icon
                    color: root.tint
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 13 }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.text
                    color: root.tone === "neutral" ? Theme.clrText : root.tint
                    font { family: "JetBrainsMono Nerd Font"; pixelSize: 11 }
                }
            }
        }
    }
}
