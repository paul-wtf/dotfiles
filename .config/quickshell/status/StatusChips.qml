import QtQuick
import qs

Row {
    id: chips

    property real maxWidth: Infinity
    signal mainFocusRequested()
    property list<StatusSource> sources: StatusSources.all

    readonly property real chipCap: {
        const naturals = []
        for (let i = 0; i < rep.count; i++) {
            const c = rep.itemAt(i)
            if (c && c.shown) naturals.push(c.naturalWidth)
        }
        if (naturals.length === 0) return Infinity
        naturals.sort((a, b) => a - b)
        let avail = maxWidth - spacing * (naturals.length - 1)
        for (let i = 0; i < naturals.length; i++) {
            const share = avail / (naturals.length - i)
            if (naturals[i] > share) return Math.max(0, share)
            avail -= naturals[i]
        }
        return Infinity
    }

    spacing: 8

    Repeater {
        id: rep
        model: chips.sources

        StatusChip {
            required property StatusSource modelData
            readonly property bool shown: modelData.active
            source: modelData
            visible: shown
            maxWidth: chips.chipCap
            onClicked: {
                chips.mainFocusRequested()
                modelData.clicked()
            }
        }
    }
}
