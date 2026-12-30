import QtQuick
import qs

Flow {
    id: chips

    signal mainFocusRequested()

    // The widest chip width at which all active chips still fit in two rows.
    readonly property real chipCap: {
        const naturals = []
        for (let i = 0; i < rep.count; i++) {
            const c = rep.itemAt(i)
            if (c?.modelData.active) naturals.push(c.naturalWidth)
        }
        const fits = cap => {
            let rows = 1, x = 0
            for (const natural of naturals) {
                const w = Math.min(natural, cap)
                if (x > 0 && x + w > width) {
                    rows++
                    x = 0
                }
                x += w + spacing
            }
            return rows <= 2
        }
        let cap = Math.min(width, Math.ceil(Math.max(0, ...naturals)))
        while (cap > 0 && !fits(cap)) cap--
        return cap
    }

    spacing: 8

    Repeater {
        id: rep
        model: StatusSources.all

        StatusChip {
            required property StatusSource modelData
            source: modelData
            visible: modelData.active
            maxWidth: chips.chipCap
            onClicked: {
                chips.mainFocusRequested()
                modelData.clicked()
            }
        }
    }
}
