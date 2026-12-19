import Quickshell
import QtQuick
import qs

Row {
    id: chips

    property real maxWidth: Infinity
    property list<StatusSource> sources: [
        StatusSource {
            active: MicState.muted
            icon: "󰍭"
            text: "Mic muted"
            tone: "alert"
            onClicked: MicState.sourceMuted ? MicState.unmuteSource() : MicState.rodeMicReset()
        },
        StatusSource {
            active: CaptureState.recording
            icon: "󰑊"
            text: "Recording"
            tone: "alert"
        },
        StatusSource {
            active: CaptureState.streaming && !CaptureState.recording
            icon: "󰐹"
            text: "Streaming"
            tone: "alert"
        },
        StatusSource {
            active: CaptureState.replayOff
            icon: "󰕧"
            text: "Replay off"
            tone: "warn"
        },
        StatusSource {
            active: ClipsState.failedShown
            icon: "󰅙"
            text: "Upload failed"
            tone: "warn"
            onClicked: ClipsState.dismissFailure()
        },
        StatusSource {
            active: ClipsState.uploading && !ClipsState.savedRecently && !ClipsState.failedShown
            icon: "󰕒"
            text: ClipsState.queued > 1 ? "Uploading · " + ClipsState.queued : "Uploading"
            tone: "info"
        },
        StatusSource {
            active: ClipsState.savedRecently && !ClipsState.failedShown
            icon: "󰄬"
            text: "Clip saved"
            tone: "info"
        },
        StatusSource {
            active: NixosState.reboot
            icon: "󰜉"
            text: "Reboot pending"
            tone: "system"
        },
        StatusSource {
            active: NixosState.ageDays > 14
            icon: "󱄅"
            text: "nixpkgs " + NixosState.ageDays + "d"
            tone: "system"
        },
        StatusSource {
            active: ServerState.down.length > 0
            icon: "󰒍"
            text: ServerState.down.length === 1 ? ServerState.down[0] + " down" : ServerState.down.length + " monitors down"
            tone: "alert"
            onClicked: Quickshell.execDetached(["xdg-open", "https://hetrixtools.com/dashboard/uptime-monitors/"])
        },
        StatusSource {
            active: ServerState.unknown
            icon: "󰒍"
            text: "Uptime unknown"
            tone: "neutral"
        },
        // Three slots: a fourth low device is not shown.
        StatusSource {
            readonly property var dev: BatteryState.low[0]
            active: dev !== undefined
            icon: dev?.kind === "mouse" ? "󰍽" : "󰁺"
            text: dev ? dev.label + " " + dev.percent + "%" : ""
            tone: "warn"
        },
        StatusSource {
            readonly property var dev: BatteryState.low[1]
            active: dev !== undefined
            icon: dev?.kind === "mouse" ? "󰍽" : "󰁺"
            text: dev ? dev.label + " " + dev.percent + "%" : ""
            tone: "warn"
        },
        StatusSource {
            readonly property var dev: BatteryState.low[2]
            active: dev !== undefined
            icon: dev?.kind === "mouse" ? "󰍽" : "󰁺"
            text: dev ? dev.label + " " + dev.percent + "%" : ""
            tone: "warn"
        },
        StatusSource {
            active: Awake.on
            icon: "󰅶"
            text: Awake.until > 0 ? "Awake · " + Awake.remaining : "Awake"
            tone: "neutral"
            onClicked: Awake.off()
        }
    ]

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
        }
    }
}
