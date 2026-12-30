pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property var  claudeLimits:    []
    property int  claudeFetchedAt: 0
    property bool claudeStale:     false
    property var  agyLimits:       []
    property int  agyFetchedAt:    0
    property bool agyStale:        false
    property var  usageStats:      null

    function claudePercent(label) {
        const v = claudeValue(label)
        return v >= 0 ? Math.round(v) + "%" : "–"
    }
    function agyPercent(suffix) {
        const max = agyValue(suffix)
        return max >= 0 ? Math.round(max) + "%" : "–"
    }
    function claudeValue(label) {
        for (const l of claudeLimits)
            if (l.label === label) return l.percent
        return -1
    }
    function agyValue(suffix) {
        return Math.max(-1, ...agyMatching(suffix).map(l => l.percent))
    }
    function agyMatching(suffix) {
        return agyLimits.filter(l => l.label.endsWith(" " + suffix))
    }

    function severity(list) {
        let worst = "normal"
        for (const l of list) {
            if (l.severity === "warning") worst = "warning"
            else if (l.severity !== "normal") return "critical"
        }
        return worst
    }
    function claudeSeverity(label) { return severity(claudeLimits.filter(l => l.label === label)) }
    function agySeverity(suffix) { return severity(agyMatching(suffix)) }

    function limitsColor(list) {
        const s = severity(list)
        return s === "critical" ? Theme.clrRed : s === "warning" ? Theme.clrYellow : Theme.clrText
    }
    readonly property color claudeColor: limitsColor(claudeLimits)
    readonly property color agyColor:    limitsColor(agyLimits)

    readonly property string claudeScript:
        Qt.resolvedUrl("scripts/claude-usage.py").toString().replace("file://", "")
    Process {
        id: claudeStatsProc
        command: ["python3", root.claudeScript, "stats"]
        running: true
        stdout: SplitParser { splitMarker: "\n"; onRead: d => {
            try { root.usageStats = JSON.parse(d) } catch (e) {} } }
    }
    Process {
        id: claudeLimitsProc
        command: ["python3", root.claudeScript, "limits"]
        running: true
        stdout: SplitParser { splitMarker: "\n"; onRead: d => {
            try {
                var r = JSON.parse(d)
                root.claudeStale = !r.ok
                if (r.ok) { root.claudeLimits = r.limits; root.claudeFetchedAt = r.fetched_at }
            } catch (e) {} } }
    }
    Process {
        id: agyLimitsProc
        command: ["python3", root.claudeScript, "agy-limits"]
        running: true
        stdout: SplitParser { splitMarker: "\n"; onRead: d => {
            try {
                var r = JSON.parse(d)
                root.agyStale = !r.ok
                if (r.ok) { root.agyLimits = r.limits; root.agyFetchedAt = r.fetched_at }
            } catch (e) {} } }
    }
    Process {
        id: remoteProc
        command: ["python3", root.claudeScript, "fetch-remote"]
        running: true
        onExited: if (!claudeStatsProc.running) claudeStatsProc.running = true
    }
    Timer {
        interval: 120000; running: true; repeat: true
        onTriggered: if (!claudeStatsProc.running) claudeStatsProc.running = true
    }
    // The usage endpoint is rate-limited.
    Timer {
        interval: 300000; running: true; repeat: true
        onTriggered: {
            if (!claudeLimitsProc.running) claudeLimitsProc.running = true
            if (!agyLimitsProc.running) agyLimitsProc.running = true
        }
    }
    Timer {
        interval: 600000; running: true; repeat: true
        onTriggered: if (!remoteProc.running) remoteProc.running = true
    }
}
