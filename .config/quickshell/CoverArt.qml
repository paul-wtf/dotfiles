// SPDX-License-Identifier: GPL-3.0-only
// Album cover with Radiant Lyrics' cover transition (meowarex/TidalLuna-Plugins,
// cover-swap/art-wave.ts): on a new cover a wave crosses the old one, with a
// ring pulse from the middle at half time. See LICENSES/GPL-3.0.txt.
//
// Unlike upstream, a cover that arrives mid swap finishes the running swap
// at once instead of keeping whichever cover shows more.
import QtQuick
import QtQuick.Effects

Item {
    id: root

    property url source: ""
    property real radius: 12
    // Off: a new cover replaces the old one once loaded, without the wave.
    // Read when the cover changes, not when it has loaded.
    property bool animated: true
    property bool swapAnimated: true
    readonly property real defaultSpanS: 3   // coverTransitionSecs
    readonly property real landTimeoutS: 2   // LAND_TIMEOUT_S

    property int current: 0
    readonly property var shown: current === 0 ? imgA : imgB
    readonly property var spare: current === 0 ? imgB : imgA

    Image { id: imgA; visible: false; asynchronous: true; mipmap: true; cache: false
            sourceSize { width: 640; height: 640 } }
    Image { id: imgB; visible: false; asynchronous: true; mipmap: true; cache: false
            sourceSize { width: 640; height: 640 } }

    function keyOf(url) {
        return String(url).replace(/\d+x\d+/, "#").split("?")[0]
    }

    onSourceChanged: follow()

    function follow() {
        if (source == "" || keyOf(source) === keyOf(shown.source))
            return
        if (swapping)
            finishSwap()
        early = null
        if (shown.status !== Image.Ready) {
            // Nothing to swap from yet: just show it.
            shown.source = source
            colour.measure(source)
            return
        }
        load(source)
    }

    // A swap ahead of `source`: TIDAL's crossfade into the next track, from
    // `startMs` (epoch) for `spanMs`. `source` catches up when the track
    // changes; if it has not within 2 s of the end, the cover goes back to it.
    property var early: null
    function preempt(url, startMs, spanMs) {
        if (shown.status !== Image.Ready || keyOf(url) === keyOf(shown.source))
            return
        if (swapping)
            finishSwap()
        early = { start: startMs / 1000, span: spanMs / 1000 }
        load(url)
    }

    function load(url) {
        swapAnimated = animated
        if (spare.source == url && spare.status === Image.Ready)
            startSwap()
        else
            spare.source = url
    }
    Connections { target: imgA; function onStatusChanged() { if (imgA.status === Image.Ready && root.spare === imgA) root.startSwap() } }
    Connections { target: imgB; function onStatusChanged() { if (imgB.status === Image.Ready && root.spare === imgB) root.startSwap() } }

    // ── Swap state (art-wave.ts drawFrame) ───────────────────────────────────
    property bool swapping: false
    property real swapStart: 0
    property real swapSpan: defaultSpanS
    property real clock: 0
    property real progress: 1
    property real pulse: 0
    property real pulseAge: -1
    property real jitter: 0
    property var fromImage: null
    property vector3d hue: Qt.vector3d(1, 1, 1)

    function strHash(s) {
        let h = 2166136261
        for (let i = 0; i < s.length; i++)
            h = Math.imul(h ^ s.charCodeAt(i), 16777619) >>> 0
        return h
    }
    function ease3(x) {
        const t = Math.min(1, Math.max(0, x))
        return t * t * (3 - 2 * t)
    }

    function startSwap() {
        const e = early
        early = null
        const now = Date.now() / 1000
        // The crossfade is over before the cover arrived: the track change swaps.
        if (e && now >= e.start + e.span)
            return
        fromImage = shown
        current = current === 0 ? 1 : 0
        const key = String(shown.source).replace(/\d+x\d+/, "#").split("?")[0]
        jitter = (strHash(key) % 1000) / 37
        colour.measure(shown.source)
        swapStart = e ? e.start : now
        swapSpan = e ? e.span : defaultSpanS
        if (e)
            landCheck.interval = (e.start + e.span + landTimeoutS - now) * 1000
        landCheck.running = !!e
        clock = 0
        progress = 0
        pulse = 0
        pulseAge = -1
        swapping = true
        if (!swapAnimated)
            finishSwap()
    }
    function finishSwap() {
        swapping = false
        progress = 1
        pulse = 0
        pulseAge = -1
        fromImage = null
    }

    Timer {
        id: landCheck
        onTriggered: root.follow()
    }

    FrameAnimation {
        running: root.swapping && root.visible
        onTriggered: {
            const now = Date.now() / 1000
            const t = now - root.swapStart
            root.clock = Math.max(0, t)
            root.progress = root.ease3(t / root.swapSpan)
            root.pulseAge = t - root.swapSpan / 2
            root.pulse = root.pulseAge >= 0 ? Math.exp(-root.pulseAge * 2.2) : 0
            if (t >= root.swapSpan)
                root.finishSwap()
        }
    }

    // The cover's most prominent vivid colour, lightened to read on a dark
    // background; accentValid stays false for covers without one (greyscale).
    property color accent: "white"
    property bool accentValid: false

    function accentOf(d) {
        const bins = 24
        const weight = new Array(bins).fill(0)
        const sx = new Array(bins).fill(0), sy = new Array(bins).fill(0), ss = new Array(bins).fill(0)
        for (let i = 0; i < d.length; i += 4) {
            const r = d[i] / 255, g = d[i + 1] / 255, b = d[i + 2] / 255
            const max = Math.max(r, g, b), min = Math.min(r, g, b)
            const s = max > 0 ? (max - min) / max : 0
            if (s < 0.2 || max < 0.15)
                continue
            let h = max === r ? (g - b) / (max - min) : max === g ? 2 + (b - r) / (max - min) : 4 + (r - g) / (max - min)
            h = ((h / 6) % 1 + 1) % 1
            const w = s * s * max
            const k = Math.floor(h * bins) % bins
            weight[k] += w
            sx[k] += Math.cos(h * 2 * Math.PI) * w
            sy[k] += Math.sin(h * 2 * Math.PI) * w
            ss[k] += s * w
        }
        let best = -1, bestW = 0
        for (let k = 0; k < bins; k++) {
            const w = weight[k] + 0.5 * (weight[(k + bins - 1) % bins] + weight[(k + 1) % bins])
            if (w > bestW) { bestW = w; best = k }
        }
        // Fewer vivid pixels than about 1 % of the sample: no accent.
        if (best < 0 || bestW < d.length / 4 * 0.01)
            return null
        let x = 0, y = 0, s = 0, w = 0
        for (const k of [(best + bins - 1) % bins, best, (best + 1) % bins]) {
            x += sx[k]; y += sy[k]; s += ss[k]; w += weight[k]
        }
        const hue = ((Math.atan2(y, x) / (2 * Math.PI)) % 1 + 1) % 1
        return Qt.hsla(hue, Math.min(0.85, Math.max(0.45, s / w)), 0.72, 1)
    }

    // Mean colour of the new cover at 4x4, punched up (art-wave.ts meanColour),
    // and the accent from a 24x24 sample.
    // Has to stay visible to paint; the cover on top hides it.
    Canvas {
        id: colour
        z: -1
        anchors.centerIn: parent
        width: 24
        height: 24
        property url pending: ""
        function measure(url) {
            pending = url
            if (isImageLoaded(url)) requestPaint()
            else loadImage(url)
        }
        onImageLoaded: requestPaint()
        onPaint: {
            if (pending == "" || !isImageLoaded(pending)) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, 24, 24)
            ctx.drawImage(pending, 0, 0, 24, 24)
            const a = root.accentOf(ctx.getImageData(0, 0, 24, 24).data)
            root.accentValid = a !== null
            if (a !== null)
                root.accent = a

            ctx.clearRect(0, 0, 24, 24)
            ctx.drawImage(pending, 0, 0, 4, 4)
            const d = ctx.getImageData(0, 0, 4, 4).data
            let r = 0, g = 0, b = 0
            for (let i = 0; i < d.length; i += 4) { r += d[i]; g += d[i + 1]; b += d[i + 2] }
            const n = (d.length / 4) * 255
            const raw = [r / n, g / n, b / n]
            const mean = (raw[0] + raw[1] + raw[2]) / 3
            const p = raw.map(v => Math.min(1, Math.max(0, mean + (v - mean) * 1.6 + 0.12)))
            root.hue = Qt.vector3d(p[0], p[1], p[2])
            unloadImage(pending)
        }
    }

    // `status` only makes the bindings re-run once the image has its size.
    function fit(img, status) {
        const iw = img.implicitWidth, ih = img.implicitHeight
        if (iw <= 0 || ih <= 0 || width <= 0 || height <= 0) return Qt.vector2d(1, 1)
        const box = width / height, art = iw / ih
        return art > box ? Qt.vector2d(box / art, 1) : Qt.vector2d(1, art / box)
    }

    // Lifted off the background by a soft shadow that follows the rounded shape.
    Item {
        id: art
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.6)
            shadowBlur: 1.0
            blurMax: 32
            shadowVerticalOffset: 6
            shadowHorizontalOffset: 0
        }

        ShaderEffect {
            anchors.fill: parent
            visible: root.shown.status === Image.Ready
            property var oldArt: root.fromImage ?? root.shown
            property var newArt: root.shown
            property real progress: root.progress
            property real clock: root.clock
            property real pulse: root.pulse
            property real pulseAge: root.pulseAge
            property real jitter: root.jitter
            property real fade: 1
            property vector2d sizePx: Qt.vector2d(width, height)
            property real cornerPx: Math.min(root.radius, Math.min(width, height) / 2)
            property vector3d hue: root.hue
            property vector2d fitOld: root.fit(oldArt, oldArt.status)
            property vector2d fitNew: root.fit(newArt, newArt.status)
            fragmentShader: Qt.resolvedUrl("shaders/cover-wave.frag.qsb")
        }

        // A thin light rim keeps the edge readable on dark covers.
        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }
    }
}
