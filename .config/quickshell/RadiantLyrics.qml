// SPDX-License-Identifier: GPL-3.0-only
// Lyrics data and playback clock as Radiant Lyrics prepares them
// (meowarex/TidalLuna-Plugins: index.ts, bracket-marks.ts, karaoke-fx.ts), with
// its default settings. The lyrics come from the RadiantBridge Luna plugin,
// which shares the responses Radiant Lyrics itself receives.
// See LICENSES/GPL-3.0.txt.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/radiant-bridge"

    property var state: null
    property var payload: null
    property string stateText: ""
    property string payloadText: ""

    function parse(text) {
        try {
            return JSON.parse(text)
        } catch (e) {
            return null
        }
    }

    // QML's JavaScript engine has no Array.prototype.flatMap.
    function flatMap(list, fn) {
        const out = []
        list.forEach((x, i) => {
            const r = fn(x, i)
            if (Array.isArray(r)) for (const v of r) out.push(v)
            else out.push(r)
        })
        return out
    }

    // The bridge replaces the files by renaming over them, which a file watch
    // can lose; a cheap re-read keeps up regardless.
    FileView {
        id: stateFile
        path: root.dir + "/state.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = stateFile.text()
            if (t === root.stateText) return
            const s = root.parse(t)
            if (s) { root.stateText = t; root.state = s }
        }
    }
    FileView {
        id: lyricsFile
        path: root.dir + "/lyrics.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = lyricsFile.text()
            if (t === root.payloadText) return
            const p = root.parse(t)
            if (p) { root.payloadText = t; root.payload = p }
        }
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: { stateFile.reload(); lyricsFile.reload() }
    }

    readonly property bool connected: state !== null
    readonly property bool playing: state?.playing ?? false
    readonly property string trackId: state?.trackId ?? ""

    // Radiant's clock on the Electron client: the last position Tidal reported,
    // plus the time since that report while playing (lyricsOffsetMs is 0).
    function nowMs() {
        if (!state)
            return 0
        return state.positionMs + (state.playing ? Date.now() - state.at : 0)
    }

    readonly property bool matches: {
        const p = payload, s = state
        if (!p || !s || !s.trackId)
            return false
        const q = p.query ?? {}
        if (p.source === "sylla")
            return String(q.tidal_id ?? "") === s.trackId
        if (q.isrc && s.isrc)
            return q.isrc === s.isrc
        return (q.title ?? "") === s.title && (q.artist ?? "") === s.artist
    }
    // Rebuilt only when the lyrics file or the track match changes, not on every
    // position update.
    property var lyrics: null
    property var model: null
    readonly property string modelKey: matches ? payloadText.length + ":" + (payload?.at ?? 0) + ":" + trackId : ""
    onModelKeyChanged: {
        const l = matches ? (payload.lyrics ?? null) : null
        lyrics = l
        model = l && Array.isArray(l.data) ? build(l) : null
    }

    // ── Normalization (index.ts normalizeLineData) ────────────────────────────
    function normalize(lyr) {
        const data = lyr.data
        if (lyr.type === "Line") {
            return data.map((l, idx) => {
                const startMs = Math.round(l.startTime * 1000)
                const endRaw = l.endTime !== undefined ? l.endTime * 1000 : (l.startTime + (l.duration ?? 0)) * 1000
                const endMs = Math.max(startMs, Math.round(endRaw))
                return {
                    text: l.text,
                    syllabus: [{ text: l.text + " ", time: startMs, duration: Math.max(1, endMs - startMs), isBackground: false }],
                    element: { key: l.element?.key ?? ("line-" + idx), singer: l.element?.singer ?? "v1000" },
                }
            })
        }
        return data.map((l, idx) => Object.assign({}, l, {
            element: { key: l.element?.key ?? ("line-" + idx), singer: l.element?.singer ?? "v1000" },
        }))
    }

    // ── Bracket marks (bracket-marks.ts) ──────────────────────────────────────
    readonly property string opens: "([{"
    readonly property string closes: ")]}"
    function strip(s) { return s.replace(/[()[\]{}]/g, "") }

    function cutAtMarks(text) {
        const pieces = []
        let from = 0
        for (let i = 0; i < text.length; i++) {
            if (opens.includes(text[i]) && i > from) {
                pieces.push(text.slice(from, i))
                from = i
            }
            if (closes.includes(text[i])) {
                let end = i + 1
                while (text[end] === " ") end++
                if (end < text.length) {
                    pieces.push(text.slice(from, end))
                    from = end
                    i = end - 1
                }
            }
        }
        pieces.push(text.slice(from))
        return pieces.filter(p => p.length > 0)
    }

    function splitSyllable(syl) {
        const pieces = cutAtMarks(syl.text)
        if (pieces.length < 2)
            return [syl]
        const total = pieces.reduce((n, p) => n + p.length, 0)
        let at = syl.time
        return pieces.map((text, i) => {
            const duration = i === pieces.length - 1 ? syl.time + syl.duration - at
                                                     : Math.round(syl.duration * text.length / total)
            const piece = Object.assign({}, syl, { text: text, time: at, duration: Math.max(1, duration) })
            at += duration
            return piece
        })
    }

    function markLine(line) {
        const out = []
        let paren = 0, brace = 0
        const syls = flatMap(line.syllabus ?? [], s => splitSyllable(s))
        for (const syl of syls) {
            const t = syl.text
            const opensP = (t.match(/[([]/g) ?? []).length
            const closesP = (t.match(/[)\]]/g) ?? []).length
            const opensB = (t.match(/\{/g) ?? []).length
            const closesB = (t.match(/\}/g) ?? []).length
            const bg = syl.isBackground || paren > 0 || opensP > 0
            const braced = brace > 0 || opensB > 0
            paren = Math.max(0, paren + opensP - closesP)
            brace = Math.max(0, brace + opensB - closesB)
            const text = strip(t)
            if (!text.trim()) {
                const last = out[out.length - 1]
                if (last && /\s$/.test(t) && !/\s$/.test(last.syl.text))
                    last.syl = Object.assign({}, last.syl, { text: last.syl.text + " " })
                continue
            }
            out.push({ syl: Object.assign({}, syl, { text: text, isBackground: bg }), braced: braced })
        }
        return out
    }

    function applyBracketMarks(data) {
        return flatMap(data, line => {
            if (!/[()[\]{}]/.test((line.syllabus ?? []).map(s => s.text).join("")))
                return [line]
            const marked = markLine(line)
            if (marked.length === 0)
                return []
            const runs = []
            for (const m of marked) {
                const run = runs[runs.length - 1]
                if (run && run[0].braced === m.braced) run.push(m)
                else runs.push([m])
            }
            return runs.map((run, i) => Object.assign({}, line, {
                syllabus: run.map(m => m.syl),
                element: Object.assign({}, line.element, { key: runs.length > 1 ? line.element.key + "-" + i : line.element.key }),
                secondSinger: run[0].braced || undefined,
            }))
        })
    }

    // ── Words (index.ts buildWordSpans, karaoke-fx.ts glyphModeFor) ───────────
    function graphemes(text) {
        // No Intl.Segmenter in QML's JavaScript: split by code point and keep
        // combining marks and variation selectors with their base character.
        const out = []
        for (const ch of Array.from(text)) {
            if (out.length && /[̀-ͯ᪰-᫿᷀-᷿⃐-⃿︀-️︠-︯‍]/.test(ch))
                out[out.length - 1] += ch
            else
                out.push(ch)
        }
        return out
    }

    function glyphMode(text, lenMs, background) {
        if (/[֐-ࣿ]/.test(text))
            return "still"
        const count = graphemes(text).length
        if (/[㐀-䶿一-鿿぀-ヿ]/.test(text))
            return count > 1 ? "climb" : "still"
        return !background && lenMs >= 1000 && count <= 7 ? "swell" : "still"
    }

    function groupWords(syllabus, ai) {
        const words = []
        let current = []
        syllabus.forEach((syl, i) => {
            current.push(syl)
            if (/\s$/.test(syl.text) || i === syllabus.length - 1) {
                words.push(current)
                current = []
            }
        })
        return words.map(group => {
            const syllables = group.map(s => ({
                text: s.text.replace(/\s+$/, ""),
                start: s.time,
                end: s.time + s.duration,
                // AI timings get a wider, softer edge (index.ts:3336-3340).
                featherEm: ai && typeof s.confidence === "number"
                    ? 0.55 + (1 - Math.max(0, Math.min(1, s.confidence))) * 1.3 : 0.75,
            }))
            const text = syllables.map(s => s.text).join("").replace(/\s/g, "")
            const start = Math.min(...syllables.map(s => s.start))
            const end = Math.max(start + 1, ...syllables.map(s => s.end))
            const bg = group[0].isBackground === true
            return { syllables: syllables, bg: bg, start: start, end: end, length: end - start,
                     mode: glyphMode(text, end - start, bg) }
        })
    }

    // A syllable counts as sung once the next one in its list starts (index.ts tick loop).
    function linkSyllables(words) {
        const flat = flatMap(words, w => w.syllables)
        flat.forEach((s, i) => s.nextStart = i + 1 < flat.length ? flat[i + 1].start : Infinity)
    }

    function trimOverlaps(words) {
        for (let i = 0; i < words.length - 1; i++) {
            const next = words[i + 1].start
            if (next > words[i].start)
                words[i].end = Math.max(words[i].start + 1, Math.min(words[i].end, next))
        }
    }

    // ── Duet sides (index.ts:3080-3138) ───────────────────────────────────────
    function assignSides(lines, agents) {
        const hasAgents = agents && Object.keys(agents).length > 0
        if (!hasAgents && !lines.some(l => l.secondSinger))
            return { sides: lines.map(() => "left"), dual: false }
        const sideOf = {}
        const persons = []
        const sides = lines.map(l => {
            if (l.secondSinger)
                return "right"
            const id = l.element?.singer ?? "v1000"
            if (!(id in sideOf)) {
                const type = agents?.[id]?.type ?? (id === "v1000" ? "group" : id === "v2000" ? "other" : "person")
                if (type === "group" || type === "other") {
                    sideOf[id] = "left"
                } else {
                    persons.push(id)
                    sideOf[id] = persons.length === 2 ? "right" : "left"
                }
            }
            return sideOf[id]
        })
        const right = sides.filter(s => s === "right").length
        if (sides.length > 0 && Math.round(right / sides.length * 100) >= 85)
            for (let i = 0; i < sides.length; i++) sides[i] = sides[i] === "right" ? "left" : "right"
        return { sides: sides, dual: sides.includes("left") && sides.includes("right") }
    }

    // ── Rows and timing entries ───────────────────────────────────────────────
    function build(lyr) {
        const ai = lyr._synthesized === true && (lyr._synthesisType === "Align" || lyr._synthesisType === "Generate")
        const lines = applyBracketMarks(normalize(lyr))
        const duet = assignSides(lines, lyr.metadata?.agents)

        const rows = []
        const entries = []
        lines.forEach((line, li) => {
            const syllabus = line.syllabus ?? []
            if (syllabus.length === 0) {
                rows.push({ kind: "spacer", height: 16, margin: 16 })
                return
            }
            const words = groupWords(syllabus, ai)
            const allBg = words.every(w => w.bg)
            const splitBg = !allBg && words.some(w => w.bg)
            const main = words.filter(w => !splitBg || !w.bg)
            const bg = splitBg ? words.filter(w => w.bg) : []
            trimOverlaps(main)
            trimOverlaps(bg)
            linkSyllables(main)
            linkSyllables(bg)
            const all = main.concat(bg)
            const entry = {
                row: rows.length,
                startMs: Math.min(...all.map(w => w.start)),
                endMs: Math.max(...main.concat(bg).map(w => w.syllables[w.syllables.length - 1].end)),
                isBg: allBg,
            }
            entries.push(entry)
            rows.push({ kind: "line", entry: entries.length - 1, main: main, bg: bg,
                        side: duet.sides[li], lineMode: lyr.type === "Line" })
        })

        // Gap spacers and break dots (index.ts:3544-3576).
        const withGaps = []
        const entryRow = {}
        let entryIdx = 0
        if (entries.length && entries[0].startMs >= 7000)
            withGaps.push({ kind: "spacer", height: 32, margin: 16, dots: { start: 0, end: entries[0].startMs } })
        rows.forEach(r => {
            if (r.kind === "line") entryRow[r.entry] = withGaps.length
            withGaps.push(r)
            if (r.kind !== "line") return
            const cur = entries[r.entry], next = entries[r.entry + 1]
            if (next && next.startMs - cur.endMs > 2500) {
                const gap = next.startMs - cur.endMs
                withGaps.push({ kind: "spacer", height: 32, margin: 16,
                                dots: gap >= 7000 ? { start: cur.endMs, end: next.startMs } : null })
            }
        })
        entries.forEach((e, i) => e.row = entryRow[i])

        return { rows: withGaps, entries: entries, dual: duet.dual, lineMode: lyr.type === "Line" }
    }
}
