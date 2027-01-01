#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ./helpers.sh

results="$(node - ../.config/quickshell/accent.js <<'JS'
const fs = require("fs")
const vm = require("vm")
vm.runInThisContext(fs.readFileSync(process.argv[2], "utf8"))

const pixels = (...runs) => Uint8ClampedArray.from(runs.flatMap(([n, rgb]) => Array(n).fill([...rgb, 255]).flat()))
const white = [255, 255, 255], red = [255, 0, 0]
const check = (name, ok) => console.log((ok ? "ok" : "bad") + "\t" + name)
const near = (deg, want) => Math.abs(avoidAlert(deg / 360) - want / 360) <= 0.001

check("grey cover has no accent", accentOf(pixels([576, [128, 128, 128]])) === null)
const blue = accentOf(pixels([576, [0, 128, 255]]))
check("blue cover: hue", blue !== null && Math.abs(blue.h - 0.583) <= 0.01)
check("blue cover: saturation clamped to 0.85", blue !== null && blue.s === 0.85)
check("dull cover: saturation raised to 0.45", accentOf(pixels([576, [90, 110, 128]]))?.s === 0.45)
check("blue cover: lightness 0.72", blue !== null && blue.l === 0.72)
check("5 of 576 vivid pixels: no accent", accentOf(pixels([571, white], [5, red])) === null)
check("76 of 576 vivid pixels: accent", accentOf(pixels([500, white], [76, red])) !== null)

check("10 moves to 2.3", near(10, 2.3))
check("35 moves to 42.3", near(35, 42.3))
check("22.3 itself moves to 42.3", near(22.3, 42.3))
check("0 stays", near(0, 0))
check("45 stays", near(45, 45))
check("200 stays", near(200, 200))
check("343.3 stays", near(343.3, 343.3))

check("white as hex", hslToHex(0, 0, 1) === "ffffff")
const teal = hslToHex(0.4722, 0.574, 0.733)
check("teal as hex, got " + teal, /^[0-9a-f]{6}$/.test(teal) &&
    [0x94, 0xe2, 0xd5].every((c, i) => Math.abs(parseInt(teal.substr(2 * i, 2), 16) - c) <= 1))
JS
)"
assert_eq "$?" "0" "node runs accent.js"

while IFS=$'\t' read -r verdict name; do
    [[ -n "$verdict" ]] && assert_eq "$verdict" "ok" "$name"
done <<< "$results"

finish
