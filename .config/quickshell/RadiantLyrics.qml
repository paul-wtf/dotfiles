// SPDX-License-Identifier: GPL-3.0-only
// Lyrics data and playback clock as Radiant Lyrics prepares them
// (meowarex/TidalLuna-Plugins: index.ts, bracket-marks.ts, karaoke-fx.ts), with
// its default settings. The lyrics come from the RadiantBridge Luna plugin,
// which shares the responses Radiant Lyrics itself receives. While Oxytide is the
// player that is shown, they come from its local API instead.
// See LICENSES/GPL-3.0.txt.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/radiant-bridge"

    readonly property bool fromOxytide: isOxytide(MediaPlayers.active)
    readonly property var state: fromOxytide ? oxytideState : bridgeState
    readonly property var payload: fromOxytide ? oxytidePayload : bridgePayload
    property var bridgeState: null
    property var bridgePayload: null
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
            if (s) { root.stateText = t; root.bridgeState = s }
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
            if (p) { root.payloadText = t; root.bridgePayload = p }
        }
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: { stateFile.reload(); lyricsFile.reload() }
    }

    // ── Oxytide ───────────────────────────────────────────────────────────────
    // Settings → Overlay & API → API in Oxytide. Asking for lyrics is what makes
    // it load them while it shows none itself.
    readonly property string oxytideApi: Quickshell.env("OXYTIDE_API") || "http://127.0.0.1:7788"
    property var oxytideState: null
    property var oxytidePayload: null
    property string oxytideText: ""
    property int oxytideSerial: 0
    property real lyricsAskedAt: 0

    onFromOxytideChanged: {
        oxytideState = null
        oxytidePayload = null
        oxytideText = ""
        lyricsAskedAt = 0
    }
    Timer {
        interval: 500
        running: root.fromOxytide
        repeat: true
        triggeredOnStart: true
        onTriggered: root.askOxytide()
    }

    function getJson(url, done) {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = () => {
            if (xhr.readyState === XMLHttpRequest.DONE)
                done(xhr.status === 200 ? parse(xhr.responseText) : null, xhr.responseText)
        }
        xhr.open("GET", url)
        xhr.send()
    }

    function askOxytide() {
        getJson(oxytideApi + "/api/now", now => {
            if (!fromOxytide) return
            if (!now) { oxytideState = null; return }
            oxytideState = {
                playing: now.playing, trackId: String(now.track?.id ?? ""), at: Date.now(),
                positionMs: (now.position ?? 0) * 1000, title: now.track?.title ?? "", artist: now.track?.artist ?? "",
            }
            const isKnown = oxytidePayload?.id === oxytideState.trackId && oxytidePayload.status !== "loading"
            if (now.track && Date.now() - lyricsAskedAt >= (isKnown ? 5000 : 500)) askOxytideForLyrics()
        })
    }

    function askOxytideForLyrics() {
        lyricsAskedAt = Date.now()
        getJson(oxytideApi + "/api/lyrics", (answer, text) => {
            if (!fromOxytide || !answer || text === oxytideText) return
            oxytideText = text
            oxytidePayload = { source: "oxytide", id: String(answer.id ?? ""), status: answer.status,
                               at: ++oxytideSerial, lyrics: fromApi(answer) }
        })
    }

    // The offset moves the lyrics and not the clock, so a click on a line seeks
    // to where it is sung.
    function fromApi(answer) {
        const sung = answer.lines.filter(l => l.text)
        if (!sung.length) return null
        const at = s => s - answer.offset
        const ms = s => Math.round(at(s) * 1000)
        if (!sung.some(l => l.words.length))
            return { type: "Line", data: sung.map(l => ({ text: l.text, startTime: at(l.start), endTime: at(l.end) })) }
        return { type: "Word", data: sung.map(l => ({
            text: l.text,
            syllabus: (l.words.length ? l.words : [l]).map(w => ({
                text: w.text + " ", time: ms(w.start), duration: Math.max(1, ms(w.end) - ms(w.start)), isBackground: false,
            })),
        })) }
    }

    readonly property bool playing: state?.playing ?? false
    readonly property string trackId: state?.trackId ?? ""
    // { coverUrl, at (epoch ms), spanMs } of TIDAL's last crossfade, from the bridge.
    readonly property var crossfade: state?.crossfade ?? null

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
        if (p.source === "oxytide")
            return p.id === s.trackId
        const q = p.query ?? {}
        if (p.source === "sylla")
            return String(q.tidal_id ?? "") === s.trackId
        if (q.isrc && s.isrc)
            return q.isrc === s.isrc
        return (q.title ?? "") === s.title && (q.artist ?? "") === s.artist
    }
    // ── TIDAL fallback ────────────────────────────────────────────────────────
    // Like Radiant, TIDAL's own line lyrics fill in when its API has none; here
    // also when the bridge has sent nothing for the track within 4 s.
    property var fallback: null
    property string fallbackFor: ""
    readonly property bool radiantHasLyrics: matches && (payload.lyrics ?? null) !== null
    readonly property bool radiantHasNone: matches && (payload.lyrics ?? null) === null
    // The current track's lookup is over and found nothing.
    readonly property bool lyricsMissing: fromOxytide
        ? radiantHasNone && payload.status !== "loading"
        : !radiantHasLyrics && fallback?.trackId === trackId && !fallback.lyrics

    onRadiantHasNoneChanged: if (radiantHasNone && !fromOxytide) fetchTidal(trackId)
    onTrackIdChanged: fallbackTimer.restart()
    Timer {
        id: fallbackTimer
        interval: 4000
        onTriggered: if (!root.fromOxytide && !root.matches && root.trackId) root.fetchTidal(root.trackId)
    }

    function fetchTidal(id) {
        if (!id || fallbackFor === id) return
        fallbackFor = id
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || id !== trackId) return
            let body = null
            try { body = xhr.status === 200 ? JSON.parse(xhr.responseText) : null } catch (e) {}
            const data = lrcToLines(body?.subtitles ?? "")
            fallback = { trackId: id, lyrics: data.length ? { type: "Line", data: data } : null }
        }
        xhr.open("GET", "http://127.0.0.1:24123/tracks/" + id + "/lyrics")
        xhr.send()
    }

    // TIDAL LRC to Line lyrics: empty rows only end the row before them.
    function lrcToLines(text) {
        const rows = []
        for (const row of text.split("\n")) {
            const m = /^\s*\[(\d+):(\d+(?:\.\d+)?)\](.*)$/.exec(row)
            if (m) rows.push({ time: parseInt(m[1]) * 60 + parseFloat(m[2]), text: m[3].trim() })
        }
        const out = []
        rows.forEach((r, i) => {
            if (!r.text) return
            const end = i + 1 < rows.length ? rows[i + 1].time : r.time + 5
            out.push({ text: r.text, startTime: r.time, endTime: end, duration: end - r.time,
                       element: { key: "L" + out.length, singer: "v1" } })
        })
        return out
    }

    // Rebuilt only when the lyrics or the track match change, not on every
    // position update.
    property var lyrics: null
    property var model: null
    property int fallbackSerial: 0
    onFallbackChanged: fallbackSerial++
    readonly property string modelKey: trackId + ":" + (radiantHasLyrics ? (fromOxytide ? "o" : "r" + payloadText.length) + ":" + (payload.at ?? 0)
        : fallback && fallback.trackId === trackId ? "f" + fallbackSerial : "none")
    onModelKeyChanged: {
        const l = radiantHasLyrics ? payload.lyrics
                : fallback && fallback.trackId === trackId ? fallback.lyrics : null
        lyrics = l
        const ok = l && Array.isArray(l.data)
        model = ok ? build(l) : null
        lines = ok ? barLines(l) : []
        positionMs = nowMs()
    }

    // ── Line list for the bar and the music overlay ───────────────────────────
    property var lines: []
    property real positionMs: 0
    readonly property bool synced: lines.length > 0
    readonly property int currentIndex: {
        let idx = -1
        for (let i = 0; i < lines.length; i++) {
            if (lines[i].time > positionMs) break
            idx = i
        }
        return idx
    }
    onStateChanged: positionMs = nowMs()
    Timer {
        interval: 50
        repeat: true
        running: root.synced && root.playing
        onTriggered: root.positionMs = root.nowMs()
    }

    function barLines(lyr) {
        return applyBracketMarks(normalize(lyr)).map(l => {
            const syl = l.syllabus ?? []
            return {
                time: syl.length ? syl[0].time : 0,
                text: syl.map(s => s.text).join("").trim(),
                // Line lyrics have no syllable timing to show.
                syllables: lyr.type === "Line" ? [] : syl.map(s => ({
                    text: s.text, time: s.time, end: s.time + Math.max(1, s.duration), bg: !!s.isBackground
                })),
            }
        })
    }

    function isOxytide(player) {
        return (player?.identity ?? "").toLowerCase() === "oxytide"
    }

    function belongTo(player) {
        return fromOxytide ? isOxytide(player) : (player?.identity ?? "").toLowerCase().includes("tidal")
    }

    function progressOf(syllable) {
        if (positionMs <= syllable.time) return 0
        if (positionMs >= syllable.end) return 1
        return (positionMs - syllable.time) / (syllable.end - syllable.time)
    }

    // A syllable ending in whitespace closes its word.
    function wordsOf(line) {
        const words = []
        let current = null
        for (const s of line.syllables || []) {
            if (!current || current.bg !== s.bg) {
                current = { bg: s.bg, syllables: [] }
                words.push(current)
            }
            current.syllables.push({ text: s.text.trim(), time: s.time, end: s.end })
            if (/\s$/.test(s.text)) current = null
        }
        return words.filter(w => w.syllables.some(s => s.text.length > 0))
    }

    function escapeHtml(t) {
        return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    function showsProgress(line, index) {
        return index === currentIndex && line.text.length > 0 && (line.syllables?.length ?? 0) > 0
    }

    // The accent can equal the text color, so callers dim the unsung rest of a line that shows progress.
    function styledLine(line, index, accent) {
        if (line.text.length === 0) return "♪"
        if (!showsProgress(line, index)) return escapeHtml(line.text)
        let out = ""
        for (const s of line.syllables)
            out += progressOf(s) > 0 ? "<font color=\"" + accent + "\">" + escapeHtml(s.text) + "</font>" : escapeHtml(s.text)
        return out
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
        let lines = applyBracketMarks(normalize(lyr))
        // The view wraps between words only, and line lyrics come as one piece.
        if (lyr.type === "Line")
            lines = lines.map(l => Object.assign({}, l, {
                syllabus: flatMap(l.syllabus, s => (s.text.match(/\S+\s*/g) ?? [s.text]).map(t => Object.assign({}, s, { text: t }))),
            }))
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
