// SPDX-License-Identifier: GPL-3.0-only
// Radiant Lyrics' lyrics view (meowarex/TidalLuna-Plugins: index.ts,
// karaoke-fx.ts, styles.css, karaoke-fx.css, lyrics-glow.css) with its default
// settings: syllable wipe, rising words, swelling and shining held notes,
// background vocals, duet sides, break dots, bubbled lines with distance blur,
// glow, and the spring scroll. See LICENSES/GPL-3.0.txt.
//
// Unlike upstream, the still-word wipe follows the playback clock: upstream
// starts it on the next 50 ms tick and lets it run on through a pause.
import QtQuick
import QtQuick.Effects

Item {
    id: view

    property var model: RadiantLyrics.model
    // Called with a position in ms when a word is tapped.
    property var seek: null

    readonly property real fontPx: 40
    readonly property real bgFontPx: 26
    readonly property real sidePad: 30          // --rl-glow-outer (textGlow 30)
    readonly property real lift: -0.088         // --rl-kf-lift, em
    readonly property color dim: Qt.rgba(1, 1, 1, 0.4)
    readonly property string family: abyss.status === FontLoader.Ready ? abyss.name : "sans-serif"

    // Radiant Lyrics loads its "AbyssFont" from the same place at run time.
    FontLoader { id: abyss; source: "https://excel.lexploits.top/extra/tidal/LyricsBold.woff2" }
    FontMetrics { id: fmMain; font.family: view.family; font.pixelSize: view.fontPx; font.weight: Font.Bold }
    FontMetrics { id: fmBg; font.family: view.family; font.pixelSize: view.bgFontPx; font.weight: Font.Bold }

    clip: true

    // ── Easing helpers ────────────────────────────────────────────────────────
    function bezierY(u, x1, y1, x2, y2) {
        // Solve x(t) = u (8 Newton steps, as index.ts cubicBezierY), return y(t).
        let t = u
        for (let i = 0; i < 8; i++) {
            const x = 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t - u
            const dx = 3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2)
            if (Math.abs(dx) < 1e-6) break
            t = Math.max(0, Math.min(1, t - x / dx))
        }
        return 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t
    }
    function dampedOsc(p0, v0, time, freq, damp) {
        const omega = Math.sqrt(freq * freq - damp * damp)
        const decay = Math.exp(-damp * time)
        return decay * (p0 * Math.cos(omega * time) + ((v0 + damp * p0) / omega) * Math.sin(omega * time))
    }
    function critRamp(time, settleS) {
        if (time <= 0) return 0
        const phase = 2 * Math.PI * time / Math.max(0.001, settleS)
        return 1 - (1 + phase) * Math.exp(-phase)
    }
    // Word lift: 2 s damped spring (karaoke-fx.ts liftKeyframes).
    function liftRise(ms) {
        if (ms <= 0) return 0
        if (ms >= 2000) return 1
        return 1 - dampedOsc(1, 0, ms / 1000, Math.sqrt(14), 3.5)
    }
    function fallEase(u) { return bezierY(Math.max(0, Math.min(1, u)), 0.22, 1, 0.36, 1) }

    // ── Clock, active set, scroll (index.ts tick) ─────────────────────────────
    property real now: 0
    property real wall: 0
    property var active: ({})
    property int revision: 0
    property int primary: -1
    property bool blurOn: false
    property int gapHold: -1
    property real lastNow: -1
    property bool scrubbed: false
    property real scrollY: 0
    property real springLockUntil: 0
    property var pendingScroll: null

    onModelChanged: {
        active = ({})
        primary = -1
        blurOn = false
        gapHold = -1
        lastNow = -1
        scrollY = 0
        revision++
    }

    FrameAnimation {
        running: view.visible && view.model !== null
        onTriggered: view.tick()
    }

    function tick() {
        const m = model
        if (!m) return
        wall = Date.now()
        const n = RadiantLyrics.nowMs()
        const delta = n - lastNow
        scrubbed = lastNow >= 0 && (delta < -100 || delta > 1000)
        lastNow = n
        now = n

        const entries = m.entries
        const set = {}
        let first = -1
        let count = 0
        for (let i = 0; i < entries.length; i++) {
            let nextStart = Infinity
            for (let j = i + 1; j < entries.length; j++)
                if (!entries[j].isBg) { nextStart = entries[j].startMs; break }
            const e = entries[i]
            const effectiveEnd = Math.max(e.endMs, Math.min(e.endMs + 2500, nextStart))
            if (e.startMs <= n && n < effectiveEnd) {
                set[i] = true
                count++
                if (first < 0) first = i
            }
        }

        let changed = count !== Object.keys(active).length
        if (!changed)
            for (const k in set) if (!active[k]) { changed = true; break }
        const prevPrimary = scrubbed ? -1 : primary
        if (changed) {
            active = set
            revision++
        }
        if (first >= 0) blurOn = true

        if (count === 0) {
            if (primary >= 0 && !scrubbed) gapHold = primary
            else {
                let hold = -1
                for (let i = 0; i < entries.length; i++)
                    if (!entries[i].isBg && entries[i].startMs <= n) hold = i
                gapHold = hold
            }
        } else {
            gapHold = -1
        }

        if (first !== primary || scrubbed) {
            primary = first
            if (first >= 0)
                scrollTo(first, prevPrimary >= 0 && count <= 1 && !scrubbed)
        }
        if (pendingScroll && wall >= springLockUntil) {
            const p = pendingScroll
            pendingScroll = null
            scrollTo(p, true)
        }
    }

    readonly property real topPad: height * 0.2
    readonly property real maxScroll: Math.max(0, column.height + topPad - height)

    function rowItem(r) { return rowRepeater.itemAt(r) }

    function scrollTo(entryIdx, sequential) {
        const e = model.entries[entryIdx]
        const item = rowItem(e.row)
        if (!item) return
        // The rect is read while the line is still scaled 0.93 around its middle.
        const top = topPad + item.y + item.blockHeight * 0.035
        const target = Math.max(0, Math.min(maxScroll, top - height * 0.2))
        const delta = target - scrollY
        if (!sequential || Math.abs(delta) < 2) {
            scrollY = target
            return
        }
        if (wall < springLockUntil) {
            pendingScroll = entryIdx
            return
        }
        if (Math.abs(delta) > height * 2) {
            smoothScroll.to = target
            smoothScroll.restart()
            return
        }
        // Spring cascade (index.ts applyScrollBounce).
        let next = null
        for (let j = entryIdx + 1; j < model.entries.length; j++)
            if (!model.entries[j].isBg) { next = model.entries[j]; break }
        const gapMs = next ? next.startMs - e.endMs : 2500
        const room = Math.max(0, Math.min(1, (gapMs - 200) / 2300))
        const damping = Math.round((0.85 - 0.12 * room) * 50) / 50
        const riseMs = Math.round(350 + 100 * room)
        const settleMs = Math.round(riseMs * 1.5)
        const step = Math.round(riseMs * 0.1)
        scrollY = target
        let counter = 0
        for (let r = Math.max(0, e.row - 5); r < Math.min(model.rows.length, e.row + 20); r++) {
            const it = rowItem(r)
            if (!it) continue
            const delay = r >= e.row ? counter * step : 0
            if (r >= e.row && model.rows[r].kind !== "spacer") counter++
            it.startSpring(delta, wall + delay, riseMs, settleMs, damping)
        }
        springLockUntil = wall + riseMs
    }

    // Row heights change after the first scroll (the remote font loads, background
    // vocals open), so the primary line is pinned again whenever they do.
    Connections {
        target: column
        function onHeightChanged() {
            if (view.primary >= 0 && !smoothScroll.running && view.wall >= view.springLockUntil)
                view.scrollTo(view.primary, false)
        }
    }

    NumberAnimation {
        id: smoothScroll
        target: view
        property: "scrollY"
        duration: 400
        easing.type: Easing.InOutQuad
    }

    function springOffset(s, t) {
        if (!s) return 0
        const el = t - s.at
        const total = s.rise + s.settle
        if (el < 0) return s.delta
        if (el >= total) return 0
        const peak = 1 + Math.exp(-s.damping * Math.PI / Math.sqrt(1 - s.damping * s.damping))
        const v = el <= s.rise ? peak * bezierY(el / s.rise, 0.41, 0, 0.12, 0.99)
                               : 1 + (peak - 1) * 0.5 * (1 + Math.cos(Math.PI * (el - s.rise) / s.settle))
        return s.delta * (1 - v)
    }

    // ── Syllable states ───────────────────────────────────────────────────────
    // 0 = dim, 1 = wiping (progress p), 2 = lit
    function stillState(row, syl) {
        if (row.lineMode)
            return row.isActive ? 2 : 0
        if (!row.isActive)
            return row.entry.startMs <= now ? 2 : 0
        if (now < syl.start) return 0
        if (now >= syl.nextStart || now > syl.end) return 2
        return 1
    }

    // ── Layout ────────────────────────────────────────────────────────────────
    // `family` is unused here but makes the calling bindings re-run once the
    // font has loaded: method calls like advanceWidth() create no dependency.
    function layoutWords(words, fm, maxWidth, alignRight, family) {
        const space = fm.advanceWidth(" ")
        const lineH = fm.font.pixelSize * 1.15
        const placed = []
        const lines = []
        let x = 0, y = 0, lineStart = 0
        words.forEach((w, i) => {
            const width = w.syllables.reduce((a, s) => a + fm.advanceWidth(s.text), 0)
            if (x > 0 && x + width > maxWidth) {
                lines.push({ from: lineStart, to: i, width: x - space })
                x = 0
                y += lineH
                lineStart = i
            }
            placed.push({ x: x, y: y, width: width })
            x += width + space
        })
        lines.push({ from: lineStart, to: words.length, width: Math.max(0, x - space) })
        if (alignRight)
            for (const l of lines)
                for (let i = l.from; i < l.to; i++) placed[i].x += maxWidth - l.width
        return { placed: placed, height: words.length ? y + lineH : 0 }
    }

    // ── Word ──────────────────────────────────────────────────────────────────
    component WordView: Item {
        id: wv
        required property var word
        required property var row
        required property bool lit
        required property real px
        required property var fm
        required property var spot

        readonly property bool split: word.mode !== "still" && !row.lineMode
        readonly property real t: row.live ? view.now : 0
        readonly property real w: view.wall
        readonly property real liftPx: view.lift * px

        x: spot.x
        y: spot.y
        width: spot.width
        height: px * 1.15

        // Still words rise once the word starts and fall back when the line ends.
        property real fallFrom: 0
        property real fallAt: 0
        Connections {
            target: wv.row
            function onIsActiveChanged() {
                if (wv.row.isActive) return
                wv.fallFrom = view.scrubbed ? 0 : wv.liftNow(view.now)
                wv.fallAt = Date.now()
            }
        }
        function liftNow(n) {
            if (row.lineMode || n < word.start) return 0
            return liftPx * view.liftRise(n - word.start)
        }
        readonly property real liftY: {
            if (row.lineMode || split) return 0
            if (row.isActive) return liftNow(t)
            const u = (w - fallAt) / 700
            return u >= 1 ? 0 : fallFrom * (1 - view.fallEase(u))
        }
        transform: Translate { y: wv.liftY }

        // Still words: one span per syllable.
        Row {
            visible: !wv.split
            Repeater {
                model: wv.split ? [] : wv.word.syllables
                delegate: Item {
                    id: sylItem
                    required property var modelData
                    readonly property int state: view.stillState(wv.row, modelData)
                    width: view.family, wv.fm.advanceWidth(modelData.text)
                    height: wv.height
                    Text {
                        id: sylText
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: sylItem.modelData.text
                        color: wv.lit ? "white" : view.dim
                        font: wv.fm.font
                        visible: !wv.lit || sylItem.state > 0
                        layer.enabled: wv.lit && sylItem.state === 1
                        layer.effect: ShaderEffect {
                            readonly property real sourceWidth: sylItem.width
                            readonly property real feather: sylItem.modelData.featherEm * wv.px
                            readonly property real edge: sourceWidth * Math.max(0, Math.min(1,
                                (wv.t - sylItem.modelData.start) / Math.max(1, sylItem.modelData.end - sylItem.modelData.start)))
                            fragmentShader: Qt.resolvedUrl("shaders/lyric-wipe.frag.qsb")
                        }
                    }
                }
            }
        }

        // Held notes: one box per letter (karaoke-fx.ts buildMotionWord, runGlyphs).
        readonly property var letters: {
            if (!split || !view.family) return []
            const out = []
            let x = 0
            word.syllables.forEach((syl, si) => {
                let o = 0
                const glyphs = RadiantLyrics.graphemes(syl.text)
                const widths = glyphs.map(g => fm.advanceWidth(g))
                const W = widths.reduce((a, b) => a + b, 0)
                glyphs.forEach((g, k) => {
                    out.push({ text: g, x: x, width: widths[k], syl: syl, o: o, W: W })
                    o += widths[k]
                    x += widths[k]
                })
            })
            return out
        }
        readonly property var motion: {
            const count = letters.length
            const climb = word.mode === "climb"
            const D = Math.max(0.001, word.length / 1000)
            const stepMs = (D * 1000 / Math.max(1, count)) * (climb ? 0.4 : 0.35)
            return {
                count: count, climb: climb,
                spacing: climb ? Math.min(stepMs, 50, 200 / Math.max(1, count)) : Math.min(stepMs, 350),
                holdS: 2 * D / Math.max(1, count),
                settleS: Math.min(3, D),
                swell: climb ? 0 : Math.max(0, Math.min(1, D - 1)),
                shine: climb ? 0 : 0.45 * Math.max(0, Math.min(1, (D - 1) / 0.5)),
                runS: Math.max(2 * D / Math.max(1, count) + 2 * Math.min(3, D), climb ? 3 : 0),
            }
        }

        Repeater {
            model: wv.letters
            delegate: Item {
                id: letter
                required property var modelData
                required property int index
                x: modelData.x
                width: modelData.width
                height: wv.height

                // Letter transform on the playback clock; frame 0 before its delay,
                // the end state after, as with fill: both.
                readonly property real local: (wv.t - wv.word.start - (index + 1) * wv.motion.spacing) / 1000
                readonly property bool started: wv.row.isActive && wv.t >= wv.word.start
                readonly property real time: Math.max(0, Math.min(wv.motion.runS, local))
                readonly property bool done: local >= wv.motion.runS
                readonly property real rise: !started ? 0 : done ? 1
                    : wv.motion.climb ? 1 - view.dampedOsc(1, 0, time, Math.sqrt(14), 3.5)
                                      : view.critRamp(time, wv.motion.settleS)
                readonly property real bump: !started || done ? 0
                    : view.critRamp(time, wv.motion.settleS) * (1 - view.critRamp(time - wv.motion.holdS, wv.motion.settleS))
                readonly property real dx: (index - (wv.motion.count - 1) / 2) * 0.5 * 0.1 * wv.motion.swell * bump * wv.px
                readonly property real dy: wv.liftPx * rise - 2.5 * wv.motion.swell * bump
                readonly property real sc: 1 + 0.1 * wv.motion.swell * bump
                readonly property real shineOpacity: {
                    if (!started || wv.motion.shine <= 0 || local <= 0 || done) return 0
                    const f = local / wv.motion.runS
                    const k = [[0, 0], [0.15, 0.8], [0.3, 1], [0.6, 0.3], [1, 0]]
                    for (let i = 1; i < k.length; i++)
                        if (f <= k[i][0])
                            return wv.motion.shine * (k[i - 1][1] + (k[i][1] - k[i - 1][1]) * (f - k[i - 1][0]) / (k[i][0] - k[i - 1][0]))
                    return 0
                }

                // Falls back over 700 ms when the line ends (karaoke-fx.ts lower).
                property var fallFrom: null
                property real fallAt: 0
                Connections {
                    target: wv.row
                    function onIsActiveChanged() {
                        if (wv.row.isActive) { letter.fallFrom = null; return }
                        letter.fallFrom = view.scrubbed ? null : { dx: letter.dx, dy: letter.dy, sc: letter.sc }
                        letter.fallAt = Date.now()
                    }
                }
                readonly property real fall: fallFrom === null ? 1 : view.fallEase((wv.w - fallAt) / 700)
                readonly property real tx: wv.row.isActive ? dx : fallFrom ? fallFrom.dx * (1 - fall) : 0
                readonly property real ty: wv.row.isActive ? dy : fallFrom ? fallFrom.dy * (1 - fall) : 0
                readonly property real ts: wv.row.isActive ? sc : fallFrom ? 1 + (fallFrom.sc - 1) * (1 - fall) : 1

                transform: [
                    Scale { origin.x: letter.width / 2; origin.y: letter.height * 0.8; xScale: letter.ts; yScale: letter.ts },
                    Translate { x: letter.tx; y: letter.ty }
                ]

                // Slice of its syllable's wipe (karaoke-fx.ts runSlice).
                readonly property int state: {
                    const s = modelData.syl
                    if (!wv.row.isActive) return wv.row.entry.startMs <= view.now ? 2 : 0
                    if (wv.t >= wv.word.end) return 2
                    if (wv.t < s.start) return 0
                    if (wv.t >= s.end) return 2
                    return 1
                }

                Text {
                    visible: wv.lit && letter.shineOpacity > 0.01
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: letter.modelData.text
                    color: "white"
                    font: wv.fm.font
                    opacity: letter.shineOpacity
                    layer.enabled: visible
                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 24; blur: 0.5 }
                }
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: letter.modelData.text
                    color: wv.lit ? "white" : view.dim
                    font: wv.fm.font
                    visible: !wv.lit || letter.state > 0
                    layer.enabled: wv.lit && letter.state === 1
                    layer.effect: ShaderEffect {
                        readonly property real sourceWidth: letter.width
                        readonly property real feather: letter.modelData.syl.featherEm * wv.px
                        readonly property real edge: letter.modelData.W * Math.max(0, Math.min(1,
                            (wv.t - letter.modelData.syl.start) / Math.max(1, letter.modelData.syl.end - letter.modelData.syl.start)))
                            - letter.modelData.o
                        fragmentShader: Qt.resolvedUrl("shaders/lyric-wipe.frag.qsb")
                    }
                }
            }
        }

        TapHandler {
            enabled: !wv.lit && !!view.seek
            onTapped: view.seek(wv.word.start)
        }
    }

    // ── Rows ──────────────────────────────────────────────────────────────────
    component LineRow: Item {
        id: lr
        required property var rowData
        readonly property var entry: view.model.entries[rowData.entry]
        readonly property int entryIdx: rowData.entry
        readonly property bool lineMode: rowData.lineMode
        readonly property bool isActive: view.revision >= 0 && view.active[entryIdx] === true
        readonly property bool rightSide: rowData.side === "right"
        readonly property bool dual: view.model.dual
        // The row sits in a Loader, so its own y is always 0.
        readonly property real rowY: parent ? parent.y : 0
        readonly property bool live: isActive || (rowY + height + view.topPad > view.scrollY - view.height
                                                  && rowY + view.topPad < view.scrollY + 2 * view.height)

        // Paddings per state (styles.css .rl-wbw-line, singer sides, dual).
        readonly property real share: dual ? width * 0.2 : 0
        readonly property real padLTarget: rightSide ? (isActive ? share : share + 20)
                                                 : (isActive ? 20 : 0)
        readonly property real padRTarget: rightSide ? (isActive ? 20 : 0)
                                                 : (isActive ? share : share + 20)
        property real padL: padLTarget
        property real padR: padRTarget
        Behavior on padL { NumberAnimation { duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1] } }
        Behavior on padR { NumberAnimation { duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1] } }
        readonly property real wrapWidth: width - padLTarget - padRTarget

        readonly property var mainLayout: view.layoutWords(rowData.main, fmMain, wrapWidth, rightSide, view.family)
        readonly property var bgLayout: view.layoutWords(rowData.bg, fmBg, wrapWidth, rightSide, view.family)

        // Background vocals show only while the line is active.
        readonly property real bgFull: rowData.bg.length ? Math.min(78, bgLayout.height + view.bgFontPx * 0.22) : 0
        property real bgHeight: isActive ? bgFull : 0
        property real bgOpacity: isActive ? 1 : 0
        property real bgShift: isActive ? 0 : 1
        Behavior on bgHeight { NumberAnimation { duration: lr.isActive ? 650 : 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
        Behavior on bgOpacity { NumberAnimation { duration: lr.isActive ? 650 : 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
        Behavior on bgShift { NumberAnimation { duration: lr.isActive ? 650 : 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }

        readonly property real blockHeight: mainLayout.height + bgHeight
        height: blockHeight + 32          // margin-bottom: 2rem

        // Bubbled: inactive lines at 0.93 from the singer's edge.
        property real lineScale: isActive ? 1 : 0.93
        Behavior on lineScale { NumberAnimation { duration: lr.isActive ? 500 : 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }

        // Blur by distance from the primary line (styles.css .rl-blur-active).
        readonly property real blurPx: {
            if (!view.blurOn || isActive || view.gapHold === entryIdx) return 0
            if (view.primary < 0) return 0.07 * view.fontPx
            const d = Math.abs(entryIdx - view.primary)
            return d === 1 ? 0.035 * view.fontPx : d === 2 ? 0.05 * view.fontPx : d === 3 ? 0.06 * view.fontPx : 0.07 * view.fontPx
        }
        property real blurNow: blurPx
        Behavior on blurNow { NumberAnimation { duration: 400; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }

        property var spring: null
        function startSpring(delta, at, rise, settle, damping) {
            spring = { delta: delta, at: at, rise: rise, settle: settle, damping: damping }
        }
        readonly property real springY: spring ? view.springOffset(spring, view.wall) : 0

        transform: [
            Scale {
                origin.x: lr.rightSide ? lr.width : 0
                origin.y: lr.blockHeight / 2
                xScale: lr.lineScale
                yScale: lr.lineScale
            },
            Translate { y: lr.springY }
        ]

        Item {
            id: content
            width: lr.width
            height: lr.blockHeight
            layer.enabled: lr.live && lr.blurNow > 0.05
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 12; blur: Math.min(1, lr.blurNow * 2.2 / 12) }

            // Dim text.
            Item {
                x: lr.padL
                width: lr.wrapWidth
                height: lr.blockHeight
                Repeater {
                    model: lr.live ? lr.rowData.main : []
                    WordView { required property var modelData; required property int index
                               word: modelData; row: lr; lit: false; px: view.fontPx; fm: fmMain; spot: lr.mainLayout.placed[index] }
                }
                Item {
                    y: lr.mainLayout.height + view.bgFontPx * 0.08 + 6 * lr.bgShift
                    width: parent.width
                    height: lr.bgHeight
                    opacity: lr.bgOpacity
                    clip: false
                    transform: Scale { origin.x: lr.rightSide ? lr.wrapWidth : 0; origin.y: lr.bgFull / 2
                                       xScale: 1 - 0.04 * lr.bgShift; yScale: 1 - 0.04 * lr.bgShift }
                    Repeater {
                        model: lr.live ? lr.rowData.bg : []
                        WordView { required property var modelData; required property int index
                                   word: modelData; row: lr; lit: false; px: view.bgFontPx; fm: fmBg; spot: lr.bgLayout.placed[index] }
                    }
                }
            }

            // Lit text, glowing while the line is active (lyrics-glow.css).
            Item {
                id: litLayer
                x: lr.padL
                width: lr.wrapWidth
                height: lr.blockHeight
                property real glow: lr.isActive ? 1 : 0
                Behavior on glow { NumberAnimation { duration: 600; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }
                layer.enabled: lr.live && glow > 0.01
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(1, 1, 1, 0.675)
                    shadowOpacity: litLayer.glow
                    shadowBlur: 1.0
                    blurMax: 18
                    shadowHorizontalOffset: 0
                    shadowVerticalOffset: 0
                }
                Repeater {
                    model: lr.live ? lr.rowData.main : []
                    WordView { required property var modelData; required property int index
                               word: modelData; row: lr; lit: true; px: view.fontPx; fm: fmMain; spot: lr.mainLayout.placed[index] }
                }
                Item {
                    y: lr.mainLayout.height + view.bgFontPx * 0.08 + 6 * lr.bgShift
                    width: parent.width
                    height: lr.bgHeight
                    opacity: lr.bgOpacity
                    transform: Scale { origin.x: lr.rightSide ? lr.wrapWidth : 0; origin.y: lr.bgFull / 2
                                       xScale: 1 - 0.04 * lr.bgShift; yScale: 1 - 0.04 * lr.bgShift }
                    Repeater {
                        model: lr.live ? lr.rowData.bg : []
                        WordView { required property var modelData; required property int index
                                   word: modelData; row: lr; lit: true; px: view.bgFontPx; fm: fmBg; spot: lr.bgLayout.placed[index] }
                    }
                }
            }
        }
    }

    component SpacerRow: Item {
        id: sr
        required property var rowData
        readonly property var dots: rowData.dots ?? null
        height: rowData.height + rowData.margin
        property var spring: null
        function startSpring(delta, at, rise, settle, damping) {
            spring = { delta: delta, at: at, rise: rise, settle: settle, damping: damping }
        }
        readonly property real blockHeight: rowData.height
        transform: Translate { y: sr.spring ? view.springOffset(sr.spring, view.wall) : 0 }

        // Break dots (karaoke-fx.ts paintBreaks, karaoke-fx.css .rl-kf-break).
        readonly property real leaveAt: dots ? dots.end - 350 : 0
        readonly property int phase: !dots ? 0 : view.now >= dots.start && view.now < leaveAt ? 1
                                               : view.now >= leaveAt && view.now < dots.end ? 2 : 0
        property int shown: 0
        onPhaseChanged: shown = (phase === 2 && shown !== 1) ? 0 : phase
        readonly property real filled: dots ? Math.max(0, Math.min(1, (view.now - dots.start) / Math.max(1, leaveAt - dots.start))) : 0

        Row {
            visible: sr.dots !== null
            x: 20
            height: sr.rowData.height
            spacing: 0.16 * view.fontPx
            opacity: sr.shown === 1 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: sr.shown === 1 ? 400 : 350; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    width: 0.4 * view.fontPx
                    height: width
                    radius: width / 2
                    color: "white"
                    opacity: 0.25 + 0.75 * Math.max(0, Math.min(1, sr.filled * 3 - index))
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                }
            }
        }
    }

    // ── Scroller ──────────────────────────────────────────────────────────────
    Item {
        id: scroller
        anchors.fill: parent
        layer.enabled: true
        layer.effect: ShaderEffect { fragmentShader: Qt.resolvedUrl("shaders/lyric-fade.frag.qsb") }

        Column {
            id: column
            x: view.sidePad
            y: view.topPad - view.scrollY
            width: view.width - 2 * view.sidePad

            Repeater {
                id: rowRepeater
                model: view.model ? view.model.rows : []
                delegate: Loader {
                    id: rowLoader
                    required property var modelData
                    width: column.width
                    sourceComponent: modelData.kind === "line" ? lineComp : spacerComp
                    function startSpring(delta, at, rise, settle, damping) {
                        if (item) item.startSpring(delta, at, rise, settle, damping)
                    }
                    readonly property real blockHeight: item ? item.blockHeight : 0
                    Component { id: lineComp; LineRow { width: rowLoader.width; rowData: rowLoader.modelData } }
                    Component { id: spacerComp; SpacerRow { width: rowLoader.width; rowData: rowLoader.modelData } }
                }
            }
        }
    }
}
