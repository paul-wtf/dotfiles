# Edge chrome, cover accent and drop-down launcher Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With the Edge connected, the desktop's main monitor loses its bar and gets a black frame with status lights, the Edge dashboard takes over the bar's parts, the accent follows the playing cover through the whole shell, and the rofi menus drop from the top edge. The `mocha` and `liquidglass` variants go.

**Architecture:** Data that lived in `Bar.qml` moves into non-visual singletons, so the bar can be absent. One singleton, `CoverAccent`, owns the cover-derived colour; `Theme.qml` turns it into an animated `accent` for QML and a stepped `accentTarget` that is pushed once per cover to Hyprland, rofi and hyprlock. `Theme.edgeMode` switches frame, gaps and panel surfaces between "bar" and "frame only". The Edge dashboard is rebuilt from small files under `.config/quickshell/edge/`.

**Tech Stack:** Quickshell 0.3 (Qt 6 QML: `Quickshell.Hyprland`, `Quickshell.Wayland`, `Quickshell.Services.SystemTray`, `Quickshell.Io`), GLSL fragment shaders compiled with `qsb`, Hyprland 0.57 Lua config through `hyprctl eval`, rofi rasi themes, the repo's bash test harness (`tests/helpers.sh`) plus `node` for pure JS, Nix/home-manager for the nixos repo part.

**Spec:** `docs/superpowers/specs/2026-12-30-edge-chrome-cover-accent-design.md`

## Global Constraints

- Branch `feat/edge-chrome` in `~/git/dotfiles` (exists, spec and plan on it). The nixos part goes on a new branch `feat/edge-chrome` in `~/git/nixos`, cut from an up-to-date `origin/master`.
- Zen is the only look. No code path, file or binding for `mocha` or `liquidglass` survives. Token and file names that contain "zen" keep their names.
- `edgeMode` is `edgeScreen !== null && !Host.isLaptop` and is reactive. Without it (laptop, Edge unplugged) the bar keeps today's layout.
- Everything on the main monitor hangs on `root.mainHidden`. Under a fullscreen game nothing on it is mapped or animates.
- One `hyprctl eval` and one write of each state file per settled accent change. Never drive them from an animated property.
- Fixed values: frame 10 px, viewport radius 16, frame colour `#000000` in edge mode, sheet surface `#181825eb`, `gaps_in` 3, `gaps_out` 16 (top 6 below a bar), rounding 10, active border 2 px, teal fallback `#94e2d5`, alert red `#f38ba8`, accent lightness 0.72, accent saturation clamped to 0.45–0.85, "no vivid colour" below 1 % of the sample, label shown 4 s, rofi width 680 px, kitty opacity 0.92, backdrop knee 0.02 and ceiling 0.03 (relative luminance).
- Font `JetBrainsMono Nerd Font` only. UI text English, exact strings as listed per task; German text that already exists stays.
- The dotfiles repo is public: no keys, no account names. Monitor names only where the repo already has them (`shell.qml`).
- Comments: default none, English where one earns its place (foreign behaviour, a missing thing, an arbitrary-looking number).
- Commits: Conventional Commits, scope `quickshell` or `rofi` in dotfiles, `hyprland`, `kitty`, `hyprlock` or `desktop` in nixos; signed (default config, never switched off); no co-author or tool attribution lines anywhere.
- No merge, no release, no `nixos-rebuild` without Paul's explicit yes. Paul approved this plan on 2026-12-30 with the instruction to stop at the open pull requests, so Task 15 ends after Step 4.
- Scratch output (screenshots, logs) goes to `~/.cache/scratch/edge-chrome/`, deleted at the end.

## Dev loop (every QML task)

The live shell runs from the nix store (`uwsm app -- quickshell`), so test against the working tree by replacing it briefly. Paul is at this desk while it runs; say so before the first swap of a session.

```bash
mkdir -p ~/.cache/scratch/edge-chrome
pkill -x quickshell; sleep 1
nvim-log run -n 40 "qs dev" -- timeout 20 qs -p /home/paul/git/dotfiles/.config/quickshell   # load check: no ERROR lines
setsid -f qs -p /home/paul/git/dotfiles/.config/quickshell > ~/.cache/scratch/edge-chrome/qs-dev.log 2>&1   # for interactive checks
# afterwards, always restore the live shell:
pkill -x qs; pkill -x quickshell; setsid -f uwsm app -- quickshell
```

Screenshots: `grim -o <output> ~/.cache/scratch/edge-chrome/<name>.png` (outputs as in `hyprctl monitors`), read the PNG with the Read tool.

Shaders: `.qsb` files are untracked build products and must match the Qt that Quickshell runs on. Build `qsb` from the system's package set once and compile after every change to a `.frag`:

```bash
QSB="$(nix build --no-link --print-out-paths ~/git/nixos#nixosConfigurations.desktop.pkgs.qt6.qtshadertools)/bin/qsb"
"$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"
```

Hyprland values that become static in the nixos repo (Task 14) are not live until Paul rebuilds. For visual checks before that, apply them by hand and note that you did:

```bash
hyprctl eval "hl.config({ general = { gaps_in = 3, col = { inactive_border = 'rgba(45475a00)' } }, decoration = { rounding = 10 } })"
```

## Review Focus

1. No player, a player without art, or art that fails to load: the accent is teal, the state files hold teal, nothing waits forever for an image.
2. Ten track skips in five seconds: Hyprland gets at most one `hyprctl eval` per cover that stayed for 250 ms, and the last cover wins everywhere.
3. The Edge is unplugged while the control center or `ClaudeOverlay` is open and a light is lit: the bar returns, the open panel re-attaches to it, no orphaned window stays mapped.
4. Six status sources already active when the shell starts: all six lights show, no label drops, and the lights row stays inside the frame.
5. A monitor with nine workspaces, or a workspace with twenty windows, or a fullscreen or floating window: the workspace map still fits its column and every workspace stays tappable.

---

### Task 1: Remove the theme variants

**Files:**
- Modify: `.config/quickshell/Theme.qml`, `shell.qml`, `Bar.qml`, `Dashboard.qml`, `Frame.qml`, `ZenPanelSurface.qml`, `SidePanel.qml`, `ClaudeOverlay.qml`, `MusicOverlay.qml`, `StatsOverlay.qml`, `scripts/powermenu.sh`, `.config/rofi/config.rasi`, `.config/rofi/launcher.rasi`
- Delete: `.config/quickshell/scripts/theme-switch.sh`, `.config/rofi/catppuccin-mocha.rasi`, `wallpapers/firewatchcatpuccinmochagreen.png`, `wallpapers/firewatch-liquidglass.png`

**Interfaces:**
- Produces: `Theme` without `variant`, `variants`, `glass`, `zen`, `setVariant`, `toggle`, `statePath`, `stateLoaded`, `hyprRestore`, `hyprLoopsOff`, `fullscreenActive`, `applyRofiTheme`, `borderColor`, `sepVisible`. Every `zen ? a : b` and `glass ? a : b` collapses to the zen value. `Theme.applyWallpaper()` takes no argument and always loads `firewatch-zen.png` without a transition. `Theme.applyHyprland()` sends today's `hyprZen` string unchanged.
- rofi: `config.rasi` uses `@theme "catppuccin-zen.rasi"`, `launcher.rasi` uses `@import "catppuccin-zen.rasi"` (relative to the file).

- [ ] **Step 1: Baseline.** In the dev loop, screenshot HDMI-A-1 and DP-3 to `before-main.png` and `before-edge.png`, and open the launcher once (`SUPER+SHIFT+RETURN`) for `before-rofi.png`.
- [ ] **Step 2: Collapse `Theme.qml`** as listed. Remove the `theme` `IpcHandler` and the `fullscreenActive` binding from `shell.qml`, the Theme touch button from `Dashboard.qml`, and from the bar and overlays every branch that only ran outside zen (classic workspace pills, island borders, separators, non-zen surfaces).
- [ ] **Step 3: rofi and scripts.** Point `powermenu.sh` at `~/.config/rofi/catppuccin-zen.rasi`. Delete the four files. Check that a relative `@theme`/`@import` resolves: `rofi -config ~/git/dotfiles/.config/rofi/config.rasi -theme ~/git/dotfiles/.config/rofi/launcher.rasi -show drun` opens themed. If rofi does not resolve relative names, use `~/.config/rofi/catppuccin-zen.rasi` and say so in the task report.
- [ ] **Step 4: Verify.** `grep -rnE "liquidglass|mocha|Theme\.(zen|glass|variant)|setVariant|theme-switch|rofi-theme" .config wallpapers` prints nothing. Load check clean. `after-main.png` and `after-edge.png` show the same layout as the baseline (compare by eye; the clock differs). `qs ipc call theme toggle` fails with an unknown target.
- [ ] **Step 5: Commit** `refactor(quickshell): drop the mocha and liquidglass variants`

### Task 2: Data singletons, and a bar that exists only when shown

**Files:**
- Create: `.config/quickshell/SysStats.qml`, `Usage.qml`, `Host.qml`
- Modify: `Bar.qml`, `shell.qml`, `Dashboard.qml`, `Frame.qml`, `StatsOverlay.qml`, `ClaudeOverlay.qml`, `NotificationPopup.qml`, `Osd.qml`

**Interfaces:**
- Produces (all `pragma Singleton`, root `Singleton {}`, as `Theme.qml` does it):
  - `Host.isLaptop: bool` (the hostname check from `Bar.qml`).
  - `SysStats`: `cpuUsage`, `cpuClock`, `cpuPower`, `cpuTemp`, `ramUsed`, `gpuUsage`, `gpuClock`, `gpuPower`, `gpuTemp`, `gpuVram`, `netDown`, `netUp` (strings, same formats as today), `cpuHistory`, `gpuHistory`, `ramHistory`, `netDownHistory`, `netUpHistory` (arrays), `netDownMax: real`; polls every 2 s as the bar does.
  - `Usage`: `claudeLimits`, `claudeFetchedAt`, `claudeStale`, `agyLimits`, `agyFetchedAt`, `agyStale`, `usageStats`, `claudePercent(label: string): string`, `agyPercent(suffix: string): string`, `limitsColor(list): color`, `claudeColor`, `agyColor`; new: `claudeValue(label: string): real` and `agyValue(suffix: string): real` (0–100, `-1` when unknown), `claudeSeverity(label): string` and `agySeverity(suffix): string` (`normal|warning|critical`, worst of the matching entries). Timers as today (120 s, 300 s, 600 s).
  - `root.edgeMode: bool` in `shell.qml` = `root.edgeScreen !== null && !Host.isLaptop`.
- `shell.qml`: `Bar`, `StatsOverlay`, `MusicOverlay` and their dismiss windows sit in `LazyLoader { active: !root.edgeMode }`. `mainClosed` handling (`onClosed`, `onScreenChanged`) moves to `Frame`, which exists in both modes; `Frame.screen` is set from `root.mainScreen`. `NotificationPopup.barScreen`, `Osd.screen` and `SidePanel.screen` take `root.mainScreen`. `Dashboard` reads the singletons itself and computes `trackLength` from its `player`; its stat and usage properties are removed from the instantiation.
- Battery, window title, cava and `trackPosition` stay in `Bar.qml`.

- [ ] **Step 1: Move the code** into the three singletons, replacing `bar.` reads at every consumer. `ClaudeOverlay` gets `property bool centred` (true when no bar exists) and then centres on its screen instead of on `islandX`.
- [ ] **Step 2: Load check and compare.** With the Edge connected: stats on the Edge update every 2 s, `ClaudeOverlay` (open it with a temporary `root.claudeOpen = true`) shows limits. Temporarily force `edgeMode` false: bar, stats overlay and music overlay work as before. Remove the temporary edits.
- [ ] **Step 3: DPMS path.** `hyprctl dispatch dpms off HDMI-A-1; sleep 5; hyprctl dispatch dpms on HDMI-A-1` (ask Paul first; his monitor goes dark for five seconds): the frame is back afterwards. This pins the `mainClosed` move.
- [ ] **Step 4: Commit** `refactor(quickshell): collect stats and usage in singletons`

### Task 3: Accent maths as testable JavaScript

**Files:**
- Create: `.config/quickshell/accent.js`, `tests/test_accent.sh`
- Modify: `.config/quickshell/CoverArt.qml` (calls the new function, behaviour unchanged)

**Interfaces:**
- Produces, in `accent.js` (plain functions, no `.pragma`, no `Qt.` calls, so `node` can load the file):
  - `accentOf(data: Uint8ClampedArray|number[]): {h: number, s: number, l: number} | null`: the algorithm of today's `CoverArt.accentOf`, returning hue 0–1, clamped saturation and `l = 0.72` instead of a `Qt.hsla` colour.
  - `avoidAlert(h: number): number`: alert hue is 343.3° (`#f38ba8`); a hue within 20° of it moves to the nearer end of the band (323.3° or 3.3°); exactly 343.3° goes to 3.3°. Input and output 0–1.
  - `hslToHex(h, s, l): string`: six lowercase hex digits, no `#`.

- [ ] **Step 1: Write the failing test** `tests/test_accent.sh` (source `helpers.sh`; evaluate with `node -e` that loads the file through `vm.runInThisContext(fs.readFileSync(...))`). Assertions:
  - 576 grey pixels (`128,128,128,255`) → `accentOf` is `null`.
  - 576 pixels `0,128,255,255` → hue within 0.01 of 0.583, `s === 0.85`, `l === 0.72`.
  - 571 white pixels and 5 pixels `255,0,0,255` → `null` (below 1 %).
  - 500 white pixels and 76 pixels `255,0,0,255` → not `null`.
  - `avoidAlert(340/360)` ≈ `323.3/360`, `avoidAlert(350/360)` ≈ `3.3/360`, `avoidAlert(0)` ≈ `3.3/360`, `avoidAlert(200/360)` unchanged, `avoidAlert(10/360)` unchanged (tolerance 0.001).
  - `hslToHex(0, 0, 1) === "ffffff"`, `hslToHex(0.4722, 0.574, 0.733) === "94e2d5"` (teal, ±1 per channel).
- [ ] **Step 2: Run** `bash tests/test_accent.sh`. Expected: FAIL, `accent.js` missing.
- [ ] **Step 3: Implement** the three functions; `CoverArt.qml` imports `accent.js` and builds its colour from the result with `Qt.hsla`.
- [ ] **Step 4: Run** `bash tests/test_accent.sh` and `bash tests/run.sh`. Expected: all pass. Dev loop: the Edge accent for the current cover is the same as before.
- [ ] **Step 5: Commit** `refactor(quickshell): move the cover accent maths into accent.js`

### Task 4: Wallpaper layer with the tower-window shader

**Files:**
- Create: `.config/quickshell/Wallpaper.qml`, `.config/quickshell/shaders/wallpaper-accent.frag`
- Modify: `shell.qml`

**Interfaces:**
- Consumes: `Theme.accent` (still the fixed teal in this task).
- Produces: `Wallpaper` (`PanelWindow`): `WlrLayer.Bottom`, namespace `wallpaper-accent`, all four anchors, `exclusiveZone: -1`, `mask: Region {}`, an `Image` of `../../wallpapers/firewatch-zen.png` (resolved like `Theme.applyWallpaper` does) with `PreserveAspectCrop` behind a `ShaderEffect`. `property color accent`. A default-property slot `sampler` that Task 5 fills.
- `shell.qml`: `Variants` over `Quickshell.screens` without the Edge screen; the instance on `root.mainScreen` has `visible: !root.mainHidden`.
- Shader uniforms: `vec3 accentHsl`. For each pixel: HSV saturation above 0.25 and hue within 25° of 170° (smoothstep over the last 5° and over saturation 0.20–0.25) selects it; selected pixels get the accent's hue and the accent's saturation scaled by the pixel's own saturation relative to 0.35, lightness kept. Bounds may be tuned by eye, within the rule that the grey-violet rest of the image stays byte-identical.

- [ ] **Step 1: Implement** window and shader, compile the `.qsb`.
- [ ] **Step 2: Identity check.** With teal: screenshot DP-2 before (live shell) and after (dev shell) and compare a 400×400 crop of sky and one of forest with `magick compare -metric AE`: 0 differing pixels. The tower windows look as before.
- [ ] **Step 3: Recolour check.** Temporarily bind `accent` to `#fab387`: tower windows and their glow are peach on HDMI-A-1 and DP-2, the sky and forest crops still differ by 0 pixels from Step 2. `hyprctl layers` lists `wallpaper-accent` above `awww` on both. Start a fullscreen window on HDMI-A-1: `hyprctl layers` no longer lists the main monitor's `wallpaper-accent`. Remove the temporary binding.
- [ ] **Step 4: Commit** `feat(quickshell): draw the wallpaper with accent-coloured tower windows`

### Task 5: `CoverAccent`, a shell-wide `Theme.accent`

**Files:**
- Create: `.config/quickshell/CoverAccent.qml`, `.config/quickshell/AccentSampler.qml`
- Modify: `Theme.qml`, `CoverArt.qml`, `Dashboard.qml`, `Wallpaper.qml`, `shell.qml`, `Bar.qml`, `WorkspaceDots.qml`

**Interfaces:**
- Consumes: `accentOf`, `avoidAlert`, `hslToHex` from Task 3; `Wallpaper.sampler` from Task 4.
- Produces:
  - `CoverAccent` (singleton): `readonly property bool valid`, `readonly property color color`, `readonly property string hex` (six digits), `property bool driven: false`, `readonly property string pendingUrl`, `function request(url: string)`, `function report(url: string, hsl)`. While `driven` is false it requests `MediaPlayers.active?.trackArtUrl` itself on every change. An empty art URL for 1500 ms, or a request that no `report` answers within 5000 ms, sets `valid` false. `report` runs `avoidAlert` on the hue.
  - `AccentSampler` (`Item` with the 24×24 `Canvas`): loads `CoverAccent.pendingUrl`, calls `CoverAccent.report(url, accentOf(data))`, measures again when its window becomes visible.
  - `Theme.accentTarget: color` = `CoverAccent.valid ? CoverAccent.color : clrTeal`; `Theme.accentHex: string`; `Theme.accent: color` follows `accentTarget` with a 1500 ms `InOutQuad` `ColorAnimation`; `signal accentSettled()` fires 250 ms after the last `accentTarget` change (restartable timer) and once at start.
  - `CoverArt`: `signal swapStarting(url source)` where it starts its measurement today; its own `accent`/`accentValid` are removed, the 4×4 `hue` measurement stays.
- `shell.qml` gives the sampler to one `Wallpaper`: the first screen that is not `mainScreen`, else `mainScreen`. `Dashboard` sets `CoverAccent.driven = true` while it exists and forwards `coverView.onSwapStarting` to `CoverAccent.request`. `dash.accent` becomes `Theme.accent`. `Theme.statIcon` and `Theme.wsActiveBg` return `accent`; `toneColor("neutral")` stays `accent` for the bar's chips.

- [ ] **Step 1: Implement** as listed.
- [ ] **Step 2: Dev loop.** Play a track with a colourful cover: clock, today cell and play button on the Edge change as before, and the tower windows on HDMI-A-1 and DP-2 change with them. A greyscale cover gives teal. Pause and close the player: teal after 1.5 s.
- [ ] **Step 3: Review Focus 1.** With no player running, start the dev shell: `CoverAccent.valid` is false (log it once with a temporary `console.log`), accent teal. Then `CoverAccent.request("file:///nonexistent.png")` through a temporary `IpcHandler`: teal after 5 s, no ERROR loop in `qs-dev.log`. Remove the temporary code.
- [ ] **Step 4: Review Focus 2.** Skip ten tracks within five seconds with a temporary `console.log` in `onAccentSettled`: the log shows at most one line per cover that stayed 250 ms, and the final accent matches the final cover.
- [ ] **Step 5: Commit** `feat(quickshell): let the playing cover set the shell accent`

### Task 6: Edge mode: four-sided black frame, gaps and border

**Files:**
- Modify: `Theme.qml`, `Frame.qml`, `shell.qml`, `NotificationPopup.qml`

**Interfaces:**
- Consumes: `root.edgeMode`, `Theme.accentHex`, `Theme.accentSettled()`.
- Produces:
  - `Theme.edgeMode: bool` (bound from `shell.qml`), `Theme.frameBg: color` (`#000000` in edge mode, else `panelBg`), `Theme.topInset: int` (`frameThickness` in edge mode, else `barHeight`; replaces `overlayTop`), `Theme.gapTop: int` (16 in edge mode, else 6), `Theme.notifTop` = `topInset + 10`.
  - `Theme.applyHyprland()` sends exactly `hl.config({ general = { gaps_out = { top = <gapTop>, right = 16, bottom = 16, left = 16 }, col = { active_border = 'rgb(<accentHex>)' } } })`, on `accentSettled` and on `edgeModeChanged`.
  - `Frame`: draws the top strip when `Theme.edgeMode`, all strips and fillets in `Theme.frameBg`, top fillets at `y = Theme.topInset`.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop with the Edge.** No bar on HDMI-A-1; a black 10 px frame on four sides with four concave corners; `hyprctl getoption general:gaps_out` shows top 16; a tiled window sits 6 px from the frame on every side (measure in a screenshot at 100 %). `hyprctl getoption general:col.active_border` shows the cover accent while music plays and `94e2d5` after stopping.
- [ ] **Step 3: Without the Edge.** Force `edgeMode` false temporarily: bar back, frame Mantle on three sides, top gap 6, fillets at the bar's lower edge. Remove the edit.
- [ ] **Step 4: Commit** `feat(quickshell): frame the main monitor on all four sides in edge mode`

### Task 7: Sheets for the control center and the usage overlay

**Files:**
- Modify: `Theme.qml`, `SidePanel.qml`, `ClaudeOverlay.qml`, `ZenPanelSurface.qml`, `shell.qml`

**Interfaces:**
- Produces: `Theme.sheetBg: color` = `#181825eb`; `Theme.sheetMode: bool` = `edgeMode`. `ZenPanelSurface` gets `property color fillColor: Theme.panelBg` and `property bool fillets: true`.
- In sheet mode: `SidePanel` has margins `frameThickness` at top, left and bottom, surface `sheetBg`, right corners radius 20, no fillets. `ClaudeOverlay` has top margin `frameThickness`, is centred, surface `sheetBg`, bottom corners radius 20, top corners square, no fillets. The dismiss windows use `Theme.topInset`. Without sheet mode both look as today.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop.** `qs ipc call` has no target for these yet, so open them with temporary `root.sidePanelOpen = true` and `root.claudeOpen = true`: both hang off the black frame with a straight edge, the wallpaper shows blurred through them, a click outside closes them. Remove the temporary code.
- [ ] **Step 3: Review Focus 3 (first half).** Open the control center, then force `edgeMode` false with a temporary `IpcHandler`: the panel is one Mantle surface with the bar and has its fillets again; `hyprctl layers` shows no second panel window. Remove the handler.
- [ ] **Step 4: Commit** `feat(quickshell): hang panels off the frame as translucent sheets`

### Task 8: Status lights and the label in the frame

**Files:**
- Create: `.config/quickshell/status/StatusSources.qml`, `.config/quickshell/status/StatusLights.qml`
- Modify: `status/StatusSource.qml`, `status/StatusChips.qml`, `Frame.qml`, `Theme.qml`

**Interfaces:**
- Produces:
  - `StatusSource` gains `property bool brief: false`; set on "Clip saved".
  - `StatusSources` (singleton): `readonly property list<StatusSource> all` (the list that `StatusChips` holds today, same order), `readonly property bool settled` (true 3 s after load). `StatusChips.sources` defaults to `StatusSources.all`.
  - `Theme.lightColor(tone: string): color`: as `toneColor`, but `neutral` is `clrSubtext0`.
  - `StatusLights` (`Item`, placed in `Frame` when `Theme.edgeMode`): a centred row in the top strip, one 44×4 px segment (radius 2, spacing 8) per active source in `lightColor`. If the row would be wider than the screen minus 2 × 200 px, segments shrink evenly. One label slot centred under the row: icon and text of the source that became active last, 30 px high, 11 px text, on a `ZenPanelSurface` with `fillColor: "#000000"` and fillets; it drops in over `Theme.durNormal`, stays 4000 ms (a `brief` source: while active), then retracts. Activations before `StatusSources.settled` drop no label. No input handling.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop.** `qs ipc call awake toggle`: a grey light appears, the label "Awake" drops and retracts after 4 s, the light stays; toggle again: the light goes. Mute the microphone: a red light and "Mic muted".
- [ ] **Step 3: Review Focus 4.** Add six temporary sources with `active: true` to `StatusSources.all` and restart the dev shell: six lights, no label, row inside the frame. With forty temporary sources the segments shrink and stay between the corners. Remove them.
- [ ] **Step 4: Review Focus 3 (second half).** With a light lit, force `edgeMode` false: the lights vanish and the chip shows in the bar.
- [ ] **Step 5: Commit** `feat(quickshell): show status as lights in the frame`

### Task 9: Edge column 1: status row, week strip, usage card, tray card

**Files:**
- Create: `.config/quickshell/edge/EdgeCard.qml`, `edge/WeekStrip.qml`, `edge/UsageCard.qml`, `edge/TrayCard.qml`
- Modify: `Dashboard.qml`, `shell.qml`

**Interfaces:**
- Consumes: `StatusSources.all`, `StatusChips`, `Usage.*Value`/`*Severity`, `Theme.accent`.
- Produces:
  - `EdgeCard` (`Rectangle`, radius 16): `property bool overBackdrop`; colour `Qt.rgba(0,0,0,0.32)` over the backdrop, else `Theme.clrSurface0`. Replaces the inline `Card`.
  - `WeekStrip`: `property date now`; seven cells Monday to Sunday with weekday letter and day number, today filled with `Theme.accent` and text `clrCrust`.
  - `UsageCard`: four rows `Claude · session`, `Claude · week`, `Antigravity · 5h`, `Antigravity · week`, each label, bar and percentage (`–` when unknown); bar fill `Theme.accent` for `normal`, `clrYellow` for `warning`, `clrRed` otherwise; `signal tapped()`.
  - `TrayCard`: `SystemTray.items` as 28 px icons drawn in `clrSubtext0` (desaturate and colourise through a layer effect), original colours while hovered or pressed; tap or left click activates, long press or right click opens the item's menu anchored to the icon; a power button (`clrSubtext0`) at the right end; `signal powerRequested()`.
  - `Dashboard`: `signal claudeRequested()`, `signal powerRequested()`. Column 1 is 500 px wide: clock, date, a status row (`StatusChips` at fixed height 26 px with `maxWidth` = column width), `WeekStrip`, `UsageCard`, `TrayCard`. The month calendar is removed.
  - `shell.qml`: `onClaudeRequested` toggles `root.claudeOpen`; `onPowerRequested` runs `powermenu.sh` after focusing the main monitor (Task 11 defines `root.focusMain()`; until then call the script directly).

- [ ] **Step 1: Implement.** The same monochrome treatment goes on the bar's tray icons and its power icon.
- [ ] **Step 2: Dev loop.** Screenshot DP-3: the column matches the mockup's order; toggling Awake shows the chip in the status row without moving anything below it, and a tap on the chip turns Awake off; a tap on the usage card opens `ClaudeOverlay` on the main monitor, a second tap closes it; the four percentages equal what `python3 .config/quickshell/scripts/claude-usage.py limits` and `agy-limits` report.
- [ ] **Step 3: Tray.** Left click on a tray icon activates it, right click opens its menu on the Edge, the menu's entries work. Touch (tap, long press) is checked with Paul in Task 15.
- [ ] **Step 4: Commit** `feat(quickshell): status, week, usage and tray on the Edge`

### Task 10: Edge column 2: workspace map

**Files:**
- Create: `.config/quickshell/edge/WorkspaceMap.qml`
- Modify: `Dashboard.qml`

**Interfaces:**
- Consumes: `Hyprland.monitors`, `Hyprland.workspaces`, `Hyprland.toplevels` (window geometry from `lastIpcObject`, as `Overview.qml` reads it), `Theme.accent`.
- Produces: `WorkspaceMap` (`Item`): `signal specialRequested(string name)`. Monitors sorted by `y`, each a rounded rectangle scaled by one factor so the widest fills the column (540 px) and the stack plus pills fits the height. Inside a monitor its workspaces (`id > 0`) sit side by side: the visible one takes three shares and shows its windows at their real proportions, each other one takes one share (never less than 28 px; beyond that the row scrolls) and shows its number. Focused monitor: 2 px outline in `Theme.accent`. Focused window: filled with `Theme.accent`; other windows `clrSurface1`. A fullscreen window fills the workspace rectangle. Windows smaller than 4 px are drawn 4 px. Tap on a workspace: `Hyprland.dispatch("hl.dsp.focus({ workspace = <id> })")`. Special workspaces that hold windows: pills under the map labelled with the name after `special:`; tap emits `specialRequested`.
- Refresh: `Hyprland.refreshToplevels()` on the raw events `openwindow`, `closewindow`, `movewindow`, `fullscreen`, `changefloatingmode`, `workspace`, `focusedmon`, and every 2 s while the dashboard is visible (resizes send no event).

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop.** The map shows three monitors in their physical order; opening, moving and closing a window shows within 2 s; a tap on a workspace of another monitor focuses it; the focused window follows `SUPER+arrow`.
- [ ] **Step 3: Review Focus 5.** Open nine workspaces on DP-2 (`for i in $(seq 11 19); do hyprctl dispatch "hl.dsp.focus({ workspace = $i })"; done` after moving focus there) and twenty kitty windows on one workspace; make one window fullscreen and one floating: the map stays inside its column, every workspace can be tapped. Close the test windows.
- [ ] **Step 4: Commit** `feat(quickshell): workspace map on the Edge`

### Task 11: Edge columns 3 and 4: stat cards, eight buttons, cover without lyrics

**Files:**
- Modify: `Dashboard.qml`, `shell.qml`

**Interfaces:**
- Consumes: `SysStats`, `WorkspaceMap.specialRequested`.
- Produces: column 3 is 620 px: the 2×2 stat grid (colours unchanged) above two rows of four `TouchButton`s, in this order and with these labels: `DND`, `Awake`, `Screenshot`, `Overview`, `Music`, `Lock`, `Panel`, `Search`. `Dashboard` gains `signal panelRequested()` and `signal searchRequested()`. Column 4 fills the rest: now playing and lyrics as today; when `showLyrics` is false the cover grows to the free height and the "No synced lyrics" text is gone.
- `shell.qml`: `function focusMain()` dispatches `hl.dsp.focus({ monitor = "<mainScreen.name>" })`; `onPanelRequested` toggles `sidePanelOpen`; `onSearchRequested` calls `focusMain()` and starts `launcher`; `onPowerRequested` calls `focusMain()` first; `specialRequested(name)` calls `focusMain()` and dispatches `hl.dsp.workspace.toggle_special("<name>")`.

- [ ] **Step 1: Check the dispatcher** by hand: `hyprctl dispatch 'hl.dsp.focus({ monitor = "HDMI-A-1" })'` moves focus. If the form differs, use what works and note it.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Dev loop.** Click each of the eight buttons with the mouse: Panel opens the control center on the main monitor, Search opens the launcher there and typing lands in it, the special pill toggles on the main monitor. Play a track without synced lyrics: the cover is large, no placeholder text. Screenshot DP-3 and compare the four columns with the mockup.
- [ ] **Step 4: Commit** `feat(quickshell): new Edge layout with panel and search buttons`

### Task 12: Brightness ceiling for the cover backdrop

**Files:**
- Modify: `.config/quickshell/shaders/kawarp-output.frag`, `KawarpBackdrop.qml`
- Create: `tests/luma.py`

**Interfaces:**
- Produces: uniforms `float lumaKnee`, `float lumaCeil` at the end of the uniform block; `KawarpBackdrop` properties `lumaKnee: 0.02` and `lumaCeil: 0.03` with one comment that these two are not Radiant Lyrics values. After the existing last step, on `c = color.rgb * canvasOpacity`:

```glsl
float L = dot(pow(c, vec3(2.2)), vec3(0.2126, 0.7152, 0.0722));
if (L > lumaKnee) {
    float span = lumaCeil - lumaKnee;
    float capped = lumaKnee + span * (1.0 - exp(-(L - lumaKnee) / span));
    c *= pow(capped / L, 1.0 / 2.2);
}
```

- `tests/luma.py <png> <x> <y> <w> <h>` prints the maximum and mean relative luminance of that region (sRGB decoded with 2.2), using only the standard library plus `magick` to convert the PNG to raw RGB.

- [ ] **Step 1: Measure today.** Live shell, a dark cover and a white cover, screenshot DP-3 each, run `luma.py` on a card-free strip of the backdrop: note max and mean for both.
- [ ] **Step 2: Implement**, compile the `.qsb`.
- [ ] **Step 3: Verify.** Dark cover: if its old maximum was below 0.02, the new mean equals the old within 2 %; if it was above, report both numbers to Paul instead of changing the knee silently. White cover: maximum at or below 0.03, and the Edge no longer looks grey next to the dark-cover screenshot.
- [ ] **Step 4: Commit** `feat(quickshell): cap the cover backdrop's brightness`

### Task 13: rofi drops from the top and follows the accent

**Files:**
- Modify: `.config/rofi/layout.rasi`, `.config/rofi/catppuccin-zen.rasi`, `.config/quickshell/Theme.qml`, `.config/quickshell/shell.qml`

**Interfaces:**
- Consumes: `Theme.accentHex`, `Theme.accentSettled()`, `Theme.topInset`, `Theme.edgeMode`, `root.mainScreen`.
- Produces:
  - `layout.rasi` window: `location: north; anchor: north; border-radius: 0px 0px 20px 20px;`, width and surface unchanged.
  - `catppuccin-zen.rasi` ends with `@import "~/.local/state/quickshell/rofi-live.rasi"`.
  - `Theme.writeLive()` writes two files, on `accentSettled`, on `edgeModeChanged` and when `Hyprland.focusedMonitor` changes (rofi only), each through one `FileView.setText`:
    - `~/.local/state/quickshell/rofi-live.rasi`:
      ```
      * { accent: #<hex>; selected-bg: #<hex>24; }
      element-text { highlight: bold #<hex>; }
      window { y-offset: <n>px; }
      ```
      with `n` = `Theme.topInset` when the focused monitor is the main one, else 0.
    - `~/.local/state/quickshell/accent-hyprlock.conf`: `$accent = rgb(<hex>)`.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify from the working tree** (the store's rofi with the repo's files): `rofi -config ~/git/dotfiles/.config/rofi/config.rasi -theme ~/git/dotfiles/.config/rofi/launcher.rasi -show combi -modi combi,window,emoji -combi-modi drun,calc -calc-inline`: flush under the top frame on HDMI-A-1, at the screen edge on DP-2, selection and search glyph in the cover's accent, `2+2` still shows the inline result. With `edgeMode` forced false it hangs directly below the bar; if rofi already keeps clear of the bar's exclusive zone, the offset in bar mode is 0 instead of `topInset`. `powermenu.sh`, `launcher emoji` and `clip-pick` use the same layout after the rebuild (Task 15).
- [ ] **Step 3: Missing file.** Move `rofi-live.rasi` away and start rofi: note whether it opens or shows an error. Task 14 seeds the file either way; put the observed behaviour in the task report.
- [ ] **Step 4: Slide.** `hyprctl eval "hl.layer_rule({ name = 'rofi-slide', match = { namespace = 'rofi' }, animation = 'slide top' })"`: the launcher slides in from the top. Note the exact form that works for Task 14.
- [ ] **Step 5: Commit** `feat(rofi): drop the menus from the top edge and follow the accent`

### Task 14: nixos repo: static Hyprland values, kitty, hyprlock

**Files (in `~/git/nixos`, branch `feat/edge-chrome`):**
- Modify: `home/program-configs/linux/hyprland.nix`, `home/program-configs/linux/hypr/animations.lua`, `home/program-configs/linux/hypr/binds.lua`, `home/program-configs/linux/hyprlock.nix`, `home/program-configs/shared/kitty.nix`, `hosts/desktop/hyprland-monitors.nix`

**Interfaces:**
- Consumes: the file formats of Task 13, the layer-rule form found in Task 13 Step 4.
- Produces:
  - `hyprland.nix`: `gaps_in = 3`; `gaps_out = { top = 6; right = 16; bottom = 16; left = 16; }`; `inactive_border = rgba surface "00"`; `rounding = 10`; the `glow` block and the comments about variants removed; layer rule `rofi-slide`. `animations.lua`: the `borderangle` and `glowangle` lines removed. `binds.lua`: the `SUPER+SHIFT+T` theme binding removed.
  - `hosts/desktop/hyprland-monitors.nix`: top gap 16 for this host; workspace 4 keeps only its monitor.
  - `kitty.nix`: `background_opacity` 0.92 on Linux, 0.80 on macOS.
  - `hyprlock.nix`: `source = "~/.local/state/quickshell/accent-hyprlock.conf"` before its use; every `rgb(94e2d5)` becomes `$accent`; `outer_color = "$accent"`.
  - A home-manager activation step that creates `rofi-live.rasi` and `accent-hyprlock.conf` with the teal values and `y-offset: 0px` if they do not exist.

- [ ] **Step 1: Branch.** `git fetch`, `git switch -c feat/edge-chrome origin/master`.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Evaluate and build.** `nix --extra-experimental-features 'nix-command flakes' build -L --no-link ~/git/nixos#nixosConfigurations.desktop.config.system.build.toplevel` and the same for `laptop`, in the background (longer than two minutes); read the output file. Expected: both build. In the built home files, `hyprland.lua` has the new gaps and no `glow`, and `hyprlock.conf` sources the accent file before the first `$accent`.
- [ ] **Step 4: Commit** `feat(hyprland): one window seam, static zen values and a sliding launcher`, `feat(kitty): 92 % opacity under Hyprland`, `feat(hyprlock): take the accent from the shell`

### Task 16: MangoHud as a strip (runs before Task 15)

Paul asked for this on 2026-12-30 while the plan was being executed and chose variant B from three rendered drafts.

**Files:**
- Modify: `.config/MangoHud/MangoHud.conf`; in `~/git/nixos`: `hosts/desktop/mangohud.nix`
- Create: `.config/MangoHud/presets.conf`

**Interfaces:**
- `MangoHud.conf` holds hotkeys, FPS limits, logging, font and colours, and `preset=1,2,3`. It must not name any row: MangoHud appends those to every preset and lets the main file win over a preset.
- `presets.conf` holds three states, and `Shift_R+F10` cycles through them:
  1. One black line, 24 px text, hanging from the middle of the top edge: FPS and frame time, graph, GPU and CPU load with temperature, VRAM, RAM, clock.
  2. A Mantle sheet at 92 % below the top edge: the above plus FPS average and lows, power, X3D mode, FPS limit, present mode and gamemode.
  3. The same sheet with every row the HUD shows today.
- Labels are Overlay1, values Text, the graph `#94e2d5`. FPS changes colour below 60, CPU load turns red from 95 %.
- The other hotkeys, the FPS limits and the blacklist stay as they are. The network row uses `enp13s0`; the current `enp14s0` does not exist any more.
- `mangohud.nix` also installs `MangoHud/presets.conf`. Without it MangoHud falls back to its built-in presets.

- [ ] **Step 1: Implement** from the drafts `b.conf` and `b.presets.conf` in `~/.cache/scratch/edge-chrome/hud/`.
- [ ] **Step 2: Render** all three states with a Vulkan client in the hidden test compositor at 3840x2160, once with three-digit FPS. No text is cut off and MangoHud logs no unknown option.
- [ ] **Step 3: Build** the desktop configuration. Both files are in the built home directory and `font_file` points to an existing font.
- [ ] **Step 4: Commit** `feat(mangohud): slim strip with two detail levels` in dotfiles and `feat(desktop): install the MangoHud presets` in nixos.

Paul checks it in a real game in Task 15: the preset hotkey under Proton, HDR, and whether the strip covers a game's compass. `position=top-left` in the first preset moves it to the corner.

### Task 15: Whole-branch check and hand-over

- [ ] **Step 1:** `bash tests/run.sh` in dotfiles: all pass. Load check clean.
- [ ] **Step 2: Spec verification 1–7 and 9** in the dev loop with the Hyprland statics applied by hand, each with a screenshot or command output in the report. For item 5, start a fullscreen game or `kitty --start-as=fullscreen`, change the track, and confirm `hyprctl layers` shows no shell layer on HDMI-A-1.
- [ ] **Step 3: With Paul at the desk** (list these for him, he does them): unplug and replug the Edge (item 6); tap and long-press a tray icon, tap Search and a special pill (item 10); look at the black frame, the lights and a red cover's accent next to an alert chip and say whether they read right.
- [ ] **Step 4: Open both pull requests** (dotfiles first; the nixos one says it needs the dotfiles input bumped after that merge). Report that they are ready. Do not merge.
- [ ] **Step 5: After Paul's explicit yes to merge and rollout only:** merge dotfiles, `nix flake update dotfiles` on the nixos branch, rebuild, then check the laptop (item 8) and items 9 and 10 on the installed system, restore nothing by hand, delete the branches and `~/.cache/scratch/edge-chrome/`.
