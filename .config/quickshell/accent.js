// SPDX-License-Identifier: GPL-3.0-only
// The most prominent vivid colour of RGBA pixel data, lightened to read on a
// dark background; null for covers without one (greyscale).
function accentOf(data) {
    const bins = 24
    const weight = new Array(bins).fill(0)
    const sx = new Array(bins).fill(0), sy = new Array(bins).fill(0), ss = new Array(bins).fill(0)
    for (let i = 0; i < data.length; i += 4) {
        const r = data[i] / 255, g = data[i + 1] / 255, b = data[i + 2] / 255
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
    if (best < 0 || bestW < data.length / 4 * 0.01)
        return null
    let x = 0, y = 0, s = 0, w = 0
    for (const k of [(best + bins - 1) % bins, best, (best + 1) % bins]) {
        x += sx[k]; y += sy[k]; s += ss[k]; w += weight[k]
    }
    const hue = ((Math.atan2(y, x) / (2 * Math.PI)) % 1 + 1) % 1
    return { h: hue, s: Math.min(0.85, Math.max(0.45, s / w)), l: 0.72 }
}

// Keeps a hue 20° away from the alert red #f38ba8, so an accent never reads as
// an alert.
function avoidAlert(h) {
    const alert = 343.3, margin = 20
    const off = ((h * 360 - alert + 540) % 360) - 180
    if (Math.abs(off) >= margin)
        return h
    // The epsilon sends the alert hue itself upwards despite rounding.
    return ((alert + (off < -1e-9 ? -margin : margin)) % 360) / 360
}

function hslToHex(h, s, l) {
    const a = s * Math.min(l, 1 - l)
    return [0, 8, 4].map(n => {
        const k = (n + h * 12) % 12
        const c = l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1))
        return Math.round(c * 255).toString(16).padStart(2, "0")
    }).join("")
}
