pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property string cpuUsage:  "0"
    property string cpuClock:  "0MHz"
    property string cpuPower:  "0W"
    property string cpuTemp:   "0"
    property string ramUsed:   "0.0"
    property string gpuUsage:  "0"
    property string gpuClock:  "0MHz"
    property string gpuPower:  "0W"
    property string gpuTemp:   "0"
    property string gpuVram:   "0M"
    property string netDown:   "0K"
    property string netUp:     "0K"

    property var  cpuHistory:      []
    property var  gpuHistory:      []
    property var  ramHistory:      []
    property var  netDownHistory:  []
    property var  netUpHistory:    []

    property real netDownMax: {
        if (netDownHistory.length === 0) return 1000
        var m = 1
        for (var i = 0; i < netDownHistory.length; i++)
            if (netDownHistory[i] > m) m = netDownHistory[i]
        return m * 1.2
    }

    function appendHistory(arr, val) {
        var a = arr.slice()
        a.push(val)
        if (a.length > 60) a.shift()
        return a
    }

    function parseNetKB(s) {
        if (!s) return 0
        var n = parseFloat(s) || 0
        if (s.indexOf("G") !== -1) return n * 1024 * 1024
        if (s.indexOf("M") !== -1) return n * 1024
        return n
    }

    Process {
        id: cpuUsageProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/cpu-usage.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) { root.cpuUsage = d.trim(); root.cpuHistory = root.appendHistory(root.cpuHistory, parseFloat(d.trim()) || 0) } } }
    }
    Process {
        id: cpuClockProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/cpu-clock.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.cpuClock = d.trim() } }
    }
    Process {
        id: cpuPowerProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/cpu-power.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.cpuPower = d.trim() } }
    }
    Process {
        id: cpuTempProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/cpu-temp.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.cpuTemp = d.trim() } }
    }
    Process {
        id: ramProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/ram.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) { root.ramUsed = d.trim(); root.ramHistory = root.appendHistory(root.ramHistory, parseFloat(d.trim()) || 0) } } }
    }
    Process {
        id: gpuUsageProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/gpu-usage.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) { root.gpuUsage = d.trim(); root.gpuHistory = root.appendHistory(root.gpuHistory, parseFloat(d.trim()) || 0) } } }
    }
    Process {
        id: gpuClockProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/gpu-clock.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.gpuClock = d.trim() } }
    }
    Process {
        id: gpuPowerProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/gpu-power.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.gpuPower = d.trim() + "W" } }
    }
    Process {
        id: gpuTempProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/gpu-temp.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.gpuTemp = d.trim() } }
    }
    Process {
        id: gpuVramProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/gpu-vram.sh").toString().replace("file://", "")]
        stdout: SplitParser { splitMarker: "\n"; onRead: d => { if (d.trim()) root.gpuVram = d.trim() } }
    }
    Process {
        id: netProc
        command: ["/bin/sh", Qt.resolvedUrl("scripts/net.sh").toString().replace("file://", "")]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: d => {
                if (!d.trim()) return
                var parts = d.trim().split(" ")
                if (parts.length >= 2) {
                    root.netDown = parts[0]
                    root.netUp   = parts[1]
                    root.netDownHistory = root.appendHistory(root.netDownHistory, root.parseNetKB(parts[0]))
                    root.netUpHistory   = root.appendHistory(root.netUpHistory,   root.parseNetKB(parts[1]))
                }
            }
        }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!cpuUsageProc.running) cpuUsageProc.running = true
            if (!cpuClockProc.running) cpuClockProc.running = true
            if (!cpuPowerProc.running) cpuPowerProc.running = true
            if (!cpuTempProc.running)  cpuTempProc.running  = true
            if (!ramProc.running)      ramProc.running      = true
            if (!gpuUsageProc.running) gpuUsageProc.running = true
            if (!gpuClockProc.running) gpuClockProc.running = true
            if (!gpuPowerProc.running) gpuPowerProc.running = true
            if (!gpuTempProc.running)  gpuTempProc.running  = true
            if (!gpuVramProc.running)  gpuVramProc.running  = true
            if (!netProc.running)      netProc.running      = true
        }
    }
}
