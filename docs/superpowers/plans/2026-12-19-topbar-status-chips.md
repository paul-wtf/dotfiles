# Top bar status chips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With the Edge connected, the desktop top bar drops everything the Edge dashboard already shows, gets per-monitor workspace dots and an app icon in the title, and shows status chips only while something differs from normal.

**Architecture:** Data components under `.config/quickshell/status/` each watch one source (a QML API or a small script under `scripts/` that prints one JSON line). `status/StatusChips.qml` maps them to a fixed, ordered list of `StatusSource` objects and renders the active ones with `StatusChip.qml`. `Bar.qml` gains one flag, `edgeMode`, that switches between today's layout and the new one.

**Tech Stack:** Quickshell 0.3 (Qt 6, QML: `Quickshell.Hyprland`, `Quickshell.Services.Pipewire`, `Quickshell.Wayland`, `Quickshell.Io`), bash + jq scripts, the repo's bash test harness (`tests/helpers.sh`), Nix/home-manager for the nixos repo part.

**Spec:** `docs/superpowers/specs/2026-12-19-topbar-status-chips-design.md`

## Global Constraints

- Branch `feat/topbar-status-chips` in `~/git/dotfiles` (exists, spec commit on it). The nixos repo part goes on a new branch `feat/topbar-status-chips` in `~/git/nixos`, cut from an up-to-date `origin/master`.
- `edgeMode == false` (laptop, or Edge unplugged) renders today's bar unchanged, workspace capsule included, no chips.
- All three theme variants (`mocha`, `liquidglass`, `zen`) render the new elements; colours, radii and fonts come from `Theme.qml` (`JetBrainsMono Nerd Font` only).
- UI text English, exact strings as listed per task.
- No keys, account or monitor names in either repo. HetrixTools keys only in `~/.config/hetrixtools/*.key`.
- Comments: default none, English where one earns its place (foreign behaviour, a missing thing, an arbitrary-looking number).
- Commits: Conventional Commits, scope `quickshell` in dotfiles, `desktop` or `hyprland` in nixos; signed (default config); no co-author or tool attribution lines anywhere.
- Thresholds: replay grace 60 s; clip-saved chip 5 s; nixpkgs stale after 14 days; battery on below 20 %, off at 25 % or charging; HetrixTools poll 60 s, errors silent for 10 min; capture poll 2 s; NixOS check every 10 min; battery poll 5 min.
- Large scratch output (screenshots, fake trees) goes to `~/.cache/scratch/topbar/`, deleted at the end.

## Dev loop (every QML task)

The live shell runs from the nix store (`uwsm app -- quickshell`), so test against the working tree by replacing it briefly:

```bash
pkill -x quickshell; sleep 1
nvim-log run -n 40 "qs dev" -- timeout 20 qs -p /home/paul/git/dotfiles/.config/quickshell   # load check: no ERROR lines
setsid -f qs -p /home/paul/git/dotfiles/.config/quickshell > ~/.cache/scratch/topbar/qs-dev.log 2>&1   # for interactive checks
# afterwards, always restore the live shell:
pkill -x qs; pkill -x quickshell; setsid -f uwsm app -- quickshell
```

Screenshot of the bar: focus HDMI-A-1, `grimblast save output ~/.cache/scratch/topbar/<name>.png`, look at the top 44 px. Theme switch for checks: `qs ipc call theme setVariant mocha|liquidglass|zen` (restore `zen` afterwards).

## Review Focus

1. Edge unplugged or replugged while the shell runs: the bar must switch between layouts live, chips disappear without the Edge.
2. Many chips at once: the chip row must not overlap the left or right groups (cap its width to the free space, elide chip text).
3. One of two HetrixTools keys failing while the other reports a down monitor: the down monitor is still shown; the failing key counts toward "Uptime unknown" only after 10 min.
4. Solaar missing, or the mouse asleep (no `Battery:` line): no chip, no log spam.
5. clips-upload not running (no `status.json`, or a stale one from before a restart of the service): treated as idle, no chip.

---

### Task 1: Local status scripts (capture, NixOS, battery)

**Files:**
- Create: `.config/quickshell/scripts/gsr-state.sh`, `.config/quickshell/scripts/nixos-state.sh`, `.config/quickshell/scripts/peripheral-battery.sh`
- Create: `tests/test_status_scripts.sh`, fixtures under `tests/fixtures/status/`

**Interfaces:**
- Produces: each script prints exactly one JSON line on stdout and exits 0 (also when its source is unavailable):
  - `gsr-state.sh` → `{"replay":bool,"recording":bool,"streaming":bool}`. Input from `${GSR_PGREP:-pgrep -a gpu-screen-recorder}`. A line with ` -r ` is replay; otherwise a line whose `-o` value starts with `rtmp://`, `rtmps://`, `srt://` or `rtsp://` is streaming; any other line is recording.
  - `nixos-state.sh` → `{"reboot":bool,"ageDays":int}`. `reboot` is true when any of `kernel`, `initrd`, `kernel-modules` resolves differently under `${BOOTED:-/run/booted-system}` and `${CURRENT:-/run/current-system}`. `ageDays` = whole days between `${NOW:-$(date +%s)}` and the `YYYYMMDD` in `nixosVersion` of `${NIXOS_VERSION_CMD:-nixos-version --json}` (third dot-separated field).
  - `peripheral-battery.sh` → `[{"name":str,"kind":str,"percent":int,"charging":bool}]`, from `${SOLAAR_SHOW:-solaar show}` with a 30 s timeout. A device starts at a line matching `^  [0-9]+: (.+)$`; its `Kind` comes from the first `^     Kind *: ` line after it; its battery from the device-level line `^     Battery: N%, BatteryStatus.X` (five spaces; the deeper-indented feature line repeats it). `charging` is false only for `DISCHARGING`. Devices without a battery line are left out. Missing solaar → `[]`.

- [ ] **Step 1: Write the failing tests** in `tests/test_status_scripts.sh` (source `helpers.sh`, call `finish` at the end), one fixture per case:
  - `gsr_replay_only`: fixture with the real replay command line (`… -r 60 … -o /home/x/Videos/Clips …`) → `{"replay":true,"recording":false,"streaming":false}`
  - `gsr_recording`: one non-replay line with `-o /home/x/Videos/rec.mp4` → recording true, replay false
  - `gsr_streaming`: `-o rtmp://example/live` → streaming true
  - `gsr_none`: empty input → all false
  - `nixos_same`: BOOTED and CURRENT fake trees with identical symlinks, `nixosVersion` `27.05.20261216.23bf328`, `NOW` = 2026-12-19 00:00 UTC → `{"reboot":false,"ageDays":3}`
  - `nixos_kernel_differs`: `kernel` points elsewhere → `reboot` true
  - `battery_discharging`: trimmed fixture (two-space device header `  1: PRO X 2`, `     Kind          : mouse`, `     Battery: 12%, BatteryStatus.DISCHARGING.` and the deeper duplicate) → `[{"name":"PRO X 2","kind":"mouse","percent":12,"charging":false}]`
  - `battery_recharging`: `BatteryStatus.RECHARGING` → `charging` true
  - `battery_asleep`: device header without battery line → `[]`
  - `battery_no_solaar`: `SOLAAR_SHOW=false` → `[]`
  Compare with `jq -c` normalised output via `assert_eq`. Fixtures are hand-written and contain no serial numbers.

- [ ] **Step 2: Run** `bash tests/test_status_scripts.sh` — expected: FAIL for every case (scripts missing).

- [ ] **Step 3: Implement the three scripts** (`#!/usr/bin/env bash`, `set -euo pipefail`, output built with `jq -cn`), executable bit set.

- [ ] **Step 4: Run** `bash tests/test_status_scripts.sh` — expected: all `ok`. Then run each script once for real and check the output is plausible (`gsr-state.sh` → replay true on paul-desktop).

- [ ] **Step 5: Commit** `feat(quickshell): status scripts for capture, NixOS and peripheral battery`

### Task 2: HetrixTools status script

**Files:**
- Create: `.config/quickshell/scripts/hetrix-status.sh`
- Modify: `tests/test_status_scripts.sh`, fixtures under `tests/fixtures/status/hetrix/`

**Interfaces:**
- Produces: `hetrix-status.sh` → `{"keys":int,"failed":int,"down":[str]}`; `keys` = number of `*.key` files in `${HETRIX_KEY_DIR:-$HOME/.config/hetrixtools}`, `failed` = keys whose request failed (curl error, non-2xx, unparsable body), `down` = names of monitors that are down, from all keys that worked. Paused monitors and monitors in maintenance are not down. Base URL `${HETRIX_API:-https://api.hetrixtools.com}`. The key is passed with `curl -K` from a process substitution, never on the command line.

- [ ] **Step 1: Check the API.** Read the HetrixTools API v3 documentation for listing uptime monitors: endpoint, auth header, pagination, the field for up/down, and how paused and maintenance monitors are marked. Note the findings as a short comment block at the top of the test file (one line each), because the fixtures depend on them.

- [ ] **Step 2: Write the failing tests:** `hetrix_no_keys` → `{"keys":0,"failed":0,"down":[]}`; `hetrix_one_down` (fixture body with one up, one down, one paused monitor) → `down` = that one name; `hetrix_one_key_fails` (two key files, `HETRIX_API` pointing at a `file://` fixture dir where one key's response is missing) → `failed` 1 and the other key's down monitor still listed; `hetrix_pagination` if the API paginates (two fixture pages). Use `file://` URLs for `HETRIX_API` if the endpoint shape allows a path-only mapping; otherwise a `HETRIX_CURL` override that maps to `cat`.

- [ ] **Step 3: Run** the tests — expected FAIL.

- [ ] **Step 4: Implement** `hetrix-status.sh`.

- [ ] **Step 5: Run** the tests — expected all `ok`. Run once with an empty key dir and once with a key file containing `invalid` (expect `failed` 1, no secret in stderr).

- [ ] **Step 6: Commit** `feat(quickshell): HetrixTools uptime status script`

### Task 3: clips-upload writes a status file (nixos repo)

**Files:**
- Create: `~/git/nixos/hosts/desktop/clips-upload-script.nix` (the `writeShellApplication` moved out of `clips-upload.nix`, as a `callPackage`-able function)
- Modify: `~/git/nixos/hosts/desktop/clips-upload.nix` (use it; add `RuntimeDirectory = "clips-upload";`)

**Interfaces:**
- Produces: `$XDG_RUNTIME_DIR/clips-upload/status.json`, written atomically (temp file + `mv`) on every change:
  `{"state":"idle"|"uploading","queued":int,"failed":bool,"failedAt":int,"savedAt":int}` (epoch seconds, 0 = never).
  - `queued`: clips not yet uploaded when a scan starts, counted down per finished clip; `state` is `uploading` while a scan has work, `idle` otherwise.
  - `failed` true after a clip is rejected or exhausts its retries, `failedAt` = that time; a successful upload sets `failed` false.
  - `savedAt` = now when `handle` finds a clip whose settle succeeded and whose mtime is less than 120 s old (a fresh clip, not a retried old one).
- The upload URL becomes `${CLIPS_UPLOAD_URL:-https://clips.paul.wtf/api/upload/token}` so a test can point it at a local fake.

- [ ] **Step 1: Branch** `git -C ~/git/nixos fetch && git -C ~/git/nixos switch -c feat/topbar-status-chips origin/master`.

- [ ] **Step 2: Move the script** into `clips-upload-script.nix` unchanged and build it alone:
  `nix --extra-experimental-features 'nix-command flakes' build -L --impure --expr '(builtins.getFlake "git+file:///home/paul/git/nixos").inputs.nixpkgs.legacyPackages.x86_64-linux.callPackage /home/paul/git/nixos/hosts/desktop/clips-upload-script.nix {}'` — expected: builds.

- [ ] **Step 3: Write the check script** `~/.cache/scratch/topbar/clips-check.sh` (not committed): fake clips dir, fake token, `STATE_DIRECTORY`/`RUNTIME_DIRECTORY` in scratch, a local Python fake server answering `POST` with 201 (second run: 500), `CLIPS_UPLOAD_URL` pointing at it; start the built binary, drop a fresh `.mp4`, then print `status.json` after each phase. Expected before the change: no `status.json` (fail).

- [ ] **Step 4: Implement** the `status` writer and the `CLIPS_UPLOAD_URL` default in the script; add `RuntimeDirectory`.

- [ ] **Step 5: Rebuild the script and run the check**: with 201 → `savedAt` set, `state` back to `idle`, `failed` false; with 500 → `failed` true after the retries (shorten the backoff only through an env override used by the check, e.g. `CLIPS_UPLOAD_BACKOFF=0`, default unchanged). Keep the output for the report.

- [ ] **Step 6: Evaluate the desktop config**: `nix --extra-experimental-features 'nix-command flakes' eval --raw /home/paul/git/nixos#nixosConfigurations.desktop.config.system.build.toplevel.drvPath` — expected: a `.drv` path, no error. No rebuild; Paul deploys.

- [ ] **Step 7: Commit** in `~/git/nixos`: `feat(desktop): clips-upload reports its state for the top bar`

### Task 4: Chip framework and `edgeMode` layout

**Files:**
- Create: `.config/quickshell/status/StatusSource.qml`, `.config/quickshell/status/StatusChip.qml`, `.config/quickshell/status/StatusChips.qml`
- Modify: `.config/quickshell/Theme.qml` (tone colours), `.config/quickshell/Bar.qml` (`edgeMode`, hidden islands, chip row), `.config/quickshell/shell.qml` (pass `edgeMode`)

**Interfaces:**
- Produces:
  - `StatusSource` (QtObject): `property bool active`, `property string icon`, `property string text`, `property string tone` (`alert|warn|info|system|neutral`), `signal clicked()`.
  - `Theme.toneColor(tone: string): color` — `alert` clrRed, `warn` clrPeach, `info` clrBlue, `system` clrMauve, `neutral` accent.
  - `StatusChip` renders one source: 26 px high pill, background = tone colour at 0.14 alpha, icon + text in tone colour (neutral: icon accent, text clrText), click emits the source's `clicked()`, text elides.
  - `StatusChips` (Row, spacing 8): `property list<StatusSource> sources`; shows only active ones, in list order; `property real maxWidth`.
  - `Bar.edgeMode: bool` — set in `shell.qml` to `root.edgeScreen !== null && !mainBar.isLaptop`.
- With `edgeMode`: `centerIsland`, `musicIsland` and `lyricsIsland` are not visible, the cava process does not run, and `StatusChips` sits horizontally centred with `maxWidth` = space between the end of the left group (Claude island) and the start of `rightIsland` minus 16 px. Without `edgeMode` the chip row is not visible.

- [ ] **Step 1: Verify the import path**: create `StatusSource.qml`, import it in `Bar.qml` with `import qs.status`; dev loop load check. If Quickshell rejects `qs.status`, use `import "status"` and note it in the task report.

- [ ] **Step 2: Implement** tone colours, `StatusChip`, `StatusChips` (with one temporary hard-coded active `StatusSource` "Test chip"), `edgeMode` and the island visibility.

- [ ] **Step 3: Dev loop check**: screenshot in `zen`, `mocha`, `liquidglass`: stats, music and lyrics islands gone, test chip centred, Claude island, tray, clock, power unchanged. Then set `edgeMode` false by hand (temporary edit) and confirm today's layout returns with music and stats. Remove the test chip and the temporary edit.

- [ ] **Step 4: Commit** `feat(quickshell): edge mode for the bar with a status chip row`

### Task 5: Workspace dots

**Files:**
- Create: `.config/quickshell/WorkspaceDots.qml`
- Modify: `.config/quickshell/Bar.qml` (left island: dots under `edgeMode`, capsule/pills otherwise)

**Interfaces:**
- Produces: `WorkspaceDots` (Row), no external properties.
  - Monitor order `["HDMI-A-1", "DP-3", "DP-2"]`, then any other monitor by name; labels `{"HDMI-A-1": "MAIN", "DP-3": "EDGE"}`, otherwise the connector name. Label 8 px, letter-spaced, `Theme.clrSubtext0` at 0.6 opacity, above the dot row.
  - A group's workspaces: ids bound to that monitor by `hyprctl workspacerules -j` (read once at start; field names checked against the real output) plus live workspaces (`Hyprland.workspaces`) on that monitor; only ids ≥ 1; sorted.
  - Dot: 8×8, radius 4; empty clrSurface1, occupied (`toplevels.values.length > 0`) clrSubtext0, focused workspace 22 px wide in `Theme.accent`, width animated with `Theme.durFast`.
  - Click: `Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })")` (the form `Dashboard.qml` uses).
  - A monitor with no workspaces shows no group.

- [ ] **Step 1: Implement** `WorkspaceDots.qml` and swap it in under `edgeMode`.
- [ ] **Step 2: Dev loop check**: groups MAIN / EDGE / DP-2 with 1 / 2 / 3, 4; switching workspaces moves the wide dot; a window opened on an unbound workspace (e.g. 6 on HDMI-A-1) adds a dot to MAIN and removes it when closed; clicking a dot focuses it. Screenshot in all three variants.
- [ ] **Step 3: Commit** `feat(quickshell): workspace dots grouped by monitor`

### Task 6: App icon in the window title

**Files:**
- Modify: `.config/quickshell/Bar.qml` (`winTitleProc`, `windowIsland`)

**Interfaces:**
- Produces: `Bar.windowClass: string`. `winTitleProc` prints class and title tab-separated (`jq -r '[.class // "", .title // ""] | @tsv'`).
- Under `edgeMode` the island's glyph is replaced by an `IconImage` (16 px) from `Quickshell.iconPath(DesktopEntries.heuristicLookup(windowClass)?.icon ?? "", true)`; when that is empty the old glyph stays. Without `edgeMode` the island is unchanged.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop check**: icons for Firefox, Discord, Tidal, a terminal; a window without desktop entry falls back to the glyph; title still elides at the old width.
- [ ] **Step 3: Commit** `feat(quickshell): app icon in the window title`

### Task 7: Mic muted chip

**Files:**
- Create: `.config/quickshell/status/MicState.qml` (`pragma Singleton`)
- Modify: `.config/quickshell/Osd.qml`, `.config/quickshell/status/StatusChips.qml`

**Interfaces:**
- Produces: `MicState`: `readonly property bool sourceMuted` (from `Pipewire.defaultAudioSource`, with its own `PwObjectTracker`), `property bool rodeMicMuted`, `readonly property bool muted: sourceMuted || rodeMicMuted`, `signal rodeMicReset()`, `function unmuteSource()`.
- `Osd.qml` sets `MicState.rodeMicMuted = rodeMutes[0] ?? false` after loading the state file and after every CC 27 on channel 0; on `MicState.rodeMicReset` it sets `rodeMutes[0] = false`, updates `MicState.rodeMicMuted` and restarts `rodeSave`.
- Chip (first in `StatusChips.sources`): active `MicState.muted`, icon `󰍭`, text `Mic muted`, tone `alert`; click: `sourceMuted` → `unmuteSource()`, else `rodeMicReset()`.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop check**: `wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1` → chip; click → unmuted, chip gone (`wpctl get-volume @DEFAULT_AUDIO_SOURCE@` shows no `[MUTED]`). Set `mutes["0"]: true` in `~/.local/state/quickshell/rode-channels.json` with the shell stopped, start it → chip; click → chip gone and file shows `false`. The Osd still shows the mic OSD on mute changes.
- [ ] **Step 3: Commit** `feat(quickshell): mic muted chip`

### Task 8: Recording and clips chips

**Files:**
- Create: `.config/quickshell/status/CaptureState.qml`, `.config/quickshell/status/ClipsState.qml`
- Modify: `.config/quickshell/status/StatusChips.qml`

**Interfaces:**
- Consumes: `scripts/gsr-state.sh` (Task 1), `status.json` (Task 3).
- Produces:
  - `CaptureState`: `replay`, `recording`, `streaming` (bools, polled every 2 s), `replayOff: !replay && !recording && !streaming && graceOver` (`graceOver` set by a 60 s single-shot timer).
  - `ClipsState`: `FileView` on `Quickshell.env("XDG_RUNTIME_DIR") + "/clips-upload/status.json"` with `watchChanges`; missing or unparsable file = idle. `uploading`, `queued`, `failedShown` (`failed && failedAt !== dismissedFailedAt`), `savedRecently` (true for 5 s after a `savedAt` change that is less than 5 s old), `function dismissFailure()`.
- Chips, in this order after the mic chip:
  - capture: `Recording` (`alert`, red dot icon `󰑊`) / `Streaming` (`alert`, `󰐹`) / `Replay off` (`warn`, `󰕧`), first match wins.
  - clips: `Upload failed` (`warn`, `󰅙`, click `dismissFailure()`) / `Uploading` or `Uploading · N` when `queued` > 1 (`info`, `󰕒`) / `Clip saved` (`info`, `󰄬`), first match wins.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop check**: normal state no chip; toggle replay off with the gsr-ui hotkey → `Replay off` (not during the first 60 s after start); start a recording → `Recording` only; write `status.json` by hand in all variants (uploading queued 3, failed, savedAt now) → expected chip each time, failed wins over uploading, click dismisses failed; delete the file → no chip.
- [ ] **Step 3: Commit** `feat(quickshell): recording and clip upload chips`

### Task 9: NixOS, server and battery chips

**Files:**
- Create: `.config/quickshell/status/NixosState.qml`, `.config/quickshell/status/ServerState.qml`, `.config/quickshell/status/BatteryState.qml`
- Modify: `.config/quickshell/status/StatusChips.qml`

**Interfaces:**
- Consumes: `nixos-state.sh`, `peripheral-battery.sh` (Task 1), `hetrix-status.sh` (Task 2).
- Produces:
  - `NixosState`: runs at start and every 10 min; `reboot`, `ageDays`.
  - `ServerState`: every 60 s; `down: list<string>`, `unknown: bool` = `keys > 0` and no fully successful poll for 10 min (a poll with `failed > 0` is not fully successful).
  - `BatteryState`: every 5 min; `low: list<{label, percent}>`; a device enters at `percent < 20 && !charging`, stays until `percent >= 25 || charging`; label = `kind` capitalised (`Mouse`), else the Solaar name.
- Chips, in this order after the clips chip:
  - `Reboot pending` (`system`, `󰜉`), and separately `nixpkgs Nd` when `ageDays > 14` (`system`, `󱄅`).
  - Servers: one name → `<name> down`, several → `N monitors down` (`alert`, `󰒍`, click opens `https://hetrixtools.com/dashboard/uptime-monitors/` via `xdg-open`); otherwise `Uptime unknown` (`neutral`, `󰒍`).
  - Battery: `<label> <percent>%` per low device (`warn`, `󰍽` for mouse, `󰁺` otherwise).

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop check** with env overrides set on the dev `qs` process: `BOOTED` pointing at a fake tree → `Reboot pending`; `NIXOS_VERSION_CMD` echoing an old date → `nixpkgs 20d`; `HETRIX_KEY_DIR` + `HETRIX_API` at the Task 2 fixtures → `<name> down`; `SOLAAR_SHOW` at the discharging fixture with 12 % → `Mouse 12%`, at 22 % after that → chip stays, at 26 % → gone. Then all overrides at once plus a muted source and a hand-written failed `status.json`: every chip visible, the row stays between the left and right groups, texts elide instead of overlapping. Without overrides on paul-desktop: none of these chips. (Scripts read the overrides from their environment, which the `Process` inherits.)
- [ ] **Step 3: Commit** `feat(quickshell): NixOS, server and peripheral battery chips`

### Task 10: Awake

**Files:**
- Create: `.config/quickshell/status/Awake.qml` (`pragma Singleton`)
- Modify: `.config/quickshell/shell.qml` (`IpcHandler` target `awake`, `IdleInhibitor`), `.config/quickshell/Dashboard.qml` (touch button), `.config/quickshell/status/StatusChips.qml`
- Modify (nixos repo, same branch as Task 3): `~/git/nixos/home/program-configs/linux/hypr/binds.lua`

**Interfaces:**
- Produces: `Awake`: `property bool on`, `property real until` (epoch ms, 0 = untimed), `function toggle()`, `function forMinutes(n: int)`, `function off()`; a timer turns it off at `until`.
- `shell.qml`: `IpcHandler { target: "awake"; function toggle(): void; function forMinutes(n: int): void }`; `IdleInhibitor { enabled: Awake.on; window: mainBar }`.
- Dashboard: `TouchButton { icon: "󰅶"; label: "Awake"; active: Awake.on; onTapped: Awake.toggle() }` after `DND`.
- Chip, last in `StatusChips.sources`: `Awake` or `Awake · H:MM` remaining (`neutral`, `󰅶`), click `Awake.off()`.
- `binds.lua`: `hl.bind(mainMod .. " + SHIFT + I", hl.dsp.exec_cmd("qs ipc call awake toggle"))` (SUPER+SHIFT+I is unused).

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Dev loop check**: `qs ipc call awake toggle` → chip `Awake`; `qs ipc call awake forMinutes 2` → `Awake · 0:02`, gone after two minutes; the Edge button toggles and shows the active state. With Awake on and no input, wait past the first timeout in `~/git/nixos/hosts/desktop/idle.nix`: the screen must not dim. With Awake off it dims as before.
- [ ] **Step 3: Commit** dotfiles `feat(quickshell): awake switch with chip and dashboard button`; nixos `feat(hyprland): bind SUPER+SHIFT+I to the awake switch`

### Task 11: Whole-branch check and hand-over

- [ ] **Step 1:** `bash tests/test_status_scripts.sh` — all `ok`.
- [ ] **Step 2:** Dev loop: normal state on paul-desktop shows no chip; screenshot of the full bar in all three variants; run through the Review Focus list. For the unplug case, disable DP-3 at runtime through `hyprctl eval` with the monitor syntax of `~/git/nixos/hosts/desktop/hyprland-monitors.nix` (`hyprctl keyword` no longer exists under the Lua config; check the disable field in the Hyprland Lua docs first), confirm the bar switches to today's layout, then re-enable DP-3 and confirm it switches back. If DP-3 cannot be disabled that way, say so in the report instead of skipping silently.
- [ ] **Step 3:** Restore the live shell, delete `~/.cache/scratch/topbar/`.
- [ ] **Step 4:** Push both branches, open one PR per repo (texts through the humanizer, no attribution), link them to each other. Do not merge, do not rebuild: Paul tests interactively and deploys.
