# Top bar without duplicates, with status chips

**Date:** 2026-12-19
**Status:** approved by Paul on 2026-12-19

## Why

The XENEON EDGE dashboard (`Dashboard.qml`, on DP-3) already shows CPU, GPU,
RAM and network with graphs, the current track with controls and lyrics, and
a large clock with a calendar. The top bar on the main monitor (`Bar.qml`,
HDMI-A-1) shows the same stats, track, lyrics and clock again. The bar should
only carry what the dashboard does not have, and otherwise stay quiet: it
speaks up when something differs from the normal state.

## Goals

- On the desktop with the Edge connected, the bar drops the stats island, the
  music island (including the visualizer) and the lyrics island.
- The workspace capsule on the left becomes rows of dots, one row per monitor.
- The window title island shows the active app's icon.
- The middle of the bar shows status chips, each only while its source
  differs from normal (see "Chips").
- An "awake" switch that pauses idle handling, started from the Edge
  dashboard or a key binding.

## Non-goals

- The laptop bar keeps today's layout and gets no chips. The chips are
  desktop-only for now. (My call; Paul can extend them later.)
- No new home for the stats and music overlays on the desktop. Their only
  entry today is a click on the islands that go away; the dashboard covers
  the same ground. On the laptop they stay reachable.
- No change to the dashboard beyond the new touch button.
- The stat collection stays in `Bar.qml`: the dashboard reads
  `mainBar.cpuUsage` and the other values from it (see `shell.qml`). Moving it
  out is a separate cleanup.

## Anti-goals

- A chip that is visible in the normal state. If a chip shows up on a
  normal day without anything being wrong, that's a bug.
- A chip that blocks or flickers: sources that poll must not make the bar
  stutter, and a chip must not appear and disappear on each poll when a
  value sits at a threshold.

## Constraints

- Same `Bar.qml` on desktop and laptop (`isLaptop` from the hostname).
- "Edge connected" means a screen named `DP-3` exists, as `shell.qml` already
  checks (`edgeScreen`). Everything new (dots, app icon, chips, removed
  islands) hangs on one flag, `edgeMode`, passed into the bar. Without the
  Edge, on the laptop or with the Edge unplugged, the bar is exactly
  today's, workspace capsule included, and shows no chips. (My call: one
  flag instead of one per feature; it keeps the old capsule as a second
  workspace implementation.)
- All three theme variants (`mocha`, `liquidglass`, `zen`) must render the new
  elements; colours and radii come from `Theme.qml`.
- UI text is English, like the dashboard ("Nothing playing", "Screenshot").
  (My call.)
- The dotfiles repo is public: no API keys, account names or monitor names
  in the repo. Keys are read from the keyring at runtime.
- Work spans two repos: `dotfiles` (QML, scripts) and `nixos`
  (`hosts/desktop/clips-upload.nix`, key binding in
  `home/program-configs/linux/hypr/binds.lua`).

## Approaches

1. **One component per source (chosen).** Each source is a small QML file
   under `.config/quickshell/status/` with a common interface. The bar shows
   the active ones through a Repeater. Where a query is simpler outside QML,
   the component runs a script from `scripts/`, as the stat islands do today.
   `Bar.qml` gets smaller, and a new source later is one file.
2. **Everything inline in `Bar.qml`.** Fastest to start, but the file is
   already 1114 lines and the "is this a deviation" logic would spread
   through it.
3. **External status daemon emitting JSON lines.** Testable without
   Quickshell, but it adds a long-running process, and the mic state lives in
   QML anyway and would have to travel out and back.

Paul chose 1.

## Layout (desktop, Edge connected)

```
[MAIN ▬ · ·  EDGE ·  DP-2 · ·  ☰ 🔍] [<app icon> Window title] [Claude 42% · 18%]
                     … status chips, centred, only when active …
                                                         [tray │ 14:32 │ ⏻]
```

- **Workspace dots** replace the capsule (both the zen capsule and the
  mocha/liquidglass pills). One group per monitor, in the order HDMI-A-1,
  DP-3, DP-2, each with a small label above (`MAIN`, `EDGE`, `DP-2`; unknown
  connectors show their connector name). A group lists the workspaces bound
  to that monitor by a workspace rule plus any other workspace currently on
  it. A dot is dim when empty, light when it has windows, and a wide accent
  bar when it is the focused workspace. Clicking a dot focuses the workspace.
  The side panel and rofi buttons stay after the dots.
- **Window title island** shows the icon of the active window's app, looked
  up from its class through the desktop entries; the current generic glyph
  is the fallback.
- **Claude island, tray, clock, power menu** stay as they are.
- **Chips** sit centred in the space between the left and right groups, in a
  fixed order (the order of the list below), never reordered by time.

## Chips

Every source component exposes the same interface:

| Property | Meaning |
|---|---|
| `active` | true while the source differs from normal |
| `icon`, `text` | what the chip shows |
| `tone` | `alert` (red), `warn` (peach), `info` (blue), `system` (mauve), `neutral` (accent) |
| `clicked()` | what a click does; may do nothing |

A shared `StatusChip.qml` renders it with theme colours.

### Mic muted (`alert`)

Normal: mic open. Active when the default PipeWire source is muted **or** the
RØDECaster mic channel (MIDI channel 0) is muted. `Osd.qml` already tracks
both (`micMuted`, `rodeMutes`); that state moves into a shared singleton that
`Osd.qml` and the chip both read. The RØDECaster only reports button presses,
so its mute state is the last known one, kept on disk as today, and can
disagree with the device after a reboot or replug. Text: `Mic muted`.
Click: unmutes the PipeWire source if that is the cause; otherwise it resets
the stored channel-0 mute to "open". One click clears a stale chip; if the
device really is muted, the next press of its button brings the state back
in line. (My call.)

### Recording and clips

gpu-screen-recorder is started in replay mode at login by gsr-ui
(`turn_on_replay_automatically_mode: turn_on_at_system_startup`). Normal is
therefore "replay running, nothing else".

- **Replay off** (`warn`): no `gpu-screen-recorder` process with `-r` is
  running. Not shown during the first 60 s after Quickshell starts, so the
  login startup does not flash it, and not while recording or streaming:
  gsr-ui has `suspend_replay_while_recording: true`, so replay stops by
  design then.
- **Recording** / **Streaming** (`alert`, with a red dot): a
  `gpu-screen-recorder` process without `-r`, writing to a file or a stream
  URL respectively.
- **Clip saved** (`info`): for 5 s after a new clip lands in
  `~/Videos/Clips`. It takes precedence over "Uploading" for those 5 s,
  because clips-upload starts the upload right after the clip lands.
- **Uploading** (`info`): while clips-upload sends a clip, with the number of
  clips still queued if more than one.
- **Upload failed** (`warn`): after a failed upload, until a clip uploads
  successfully. It takes precedence over "Uploading": clips-upload retries
  failed clips on every new clip and every 30 minutes, and the chip must not
  flip between the two on each retry. Click dismisses it.

clips-upload only runs when its token file exists; without it there are no
clip events at all, which is fine (the token is there on the desktop).

Process state comes from polling `pgrep -a gpu-screen-recorder` every 2 s.
Every status poller (this one, the clips file, HetrixTools, nixos-state,
Solaar) runs only while the bar is in edge mode.
The clip states come from clips-upload: it writes a small JSON status file
(`$XDG_RUNTIME_DIR/clips-upload/status.json`, e.g.
`{"state":"uploading","queued":2}` / `"failed"` / `"idle"`, and a `saved`
event with a timestamp) that the component watches with a `FileView`. That
change goes into `hosts/desktop/clips-upload.nix` in the nixos repo. Upload
percentage is out of scope; curl's progress output is not worth parsing for
this.

### NixOS state (`system`)

- **Reboot pending:** `/run/booted-system/{kernel,initrd,kernel-modules}`
  differ from `/run/current-system/...`.
- **Stale system:** the deployed nixpkgs is older than 14 days, read from the
  date in `nixos-version --json` (`nixosVersion` carries nixpkgs'
  `lastModified` date, e.g. `27.05.20261216.…`). Text: `nixpkgs 15d`. This
  measures the running system, not the local clone. (14 days is my call.)

Checked by a script every 10 minutes and once at start.

### Server status (`alert`)

Active when any HetrixTools uptime monitor is down, across every account
that has a token. Paused monitors and monitors in maintenance do not
count. Tokens are read from the Secret Service (gnome-keyring) with
`secret-tool search --all service hetrixtools`, one item per account, so
no token is stored in a plain file. Paul stores them with
`secret-tool store --label='HetrixTools <name>' service hetrixtools account <name>`;
until then the source stays inactive and is tested with a fake token
command (`HETRIX_TOKENS_CMD`). The token reaches curl on stdin
(`-H @-`), never in its arguments. Text: the monitor's name if one is
down, `N monitors down` otherwise. Click opens the HetrixTools
dashboard in the browser.

Polled by a script every 60 s (the API is rate-limited per minute). API
errors stay silent for 10 minutes; after that the chip shows
`Uptime unknown` with `neutral` tone, so a broken key does not go unnoticed
forever. No token, or a locked keyring: the source stays inactive. The
exact endpoint and the field that carries a monitor's state must be
checked against the HetrixTools API v3 documentation.

### Peripheral battery (`warn`)

The mouse (Logitech PRO X Superlight 2) through Solaar: active below 20 %
while discharging. `solaar show` prints
`Battery: 58%, BatteryStatus.DISCHARGING.`; it takes a few seconds, so it
runs every 5 minutes. To avoid flicker at the threshold, the chip clears
only at 25 % or when charging. Text: `Mouse 12%`. Other devices Solaar lists
with a battery get the same treatment, named by Solaar's device name.

### Awake (`neutral`)

Normal: off. While on, a logind idle lock (`systemd-inhibit --what=idle`)
is held for as long as the shell runs; hypridle then does not dim, lock or
blank, also under fullscreen windows. Ways to turn it on:

- A new touch button `Awake` on the Edge dashboard (toggles, untimed).
- An IPC target `awake` with `toggle()` and `forMinutes(n)`, bound to a key
  in `home/program-configs/linux/hypr/binds.lua` in the nixos repo (toggle;
  the key itself is the builder's choice, avoiding existing binds).

Chip text `Awake`, or `Awake · 1:12` when timed. Click turns it off. The
state does not survive a Quickshell restart.

## What is left to the builder

- Splitting `Bar.qml`: which islands become their own files is open, as long
  as the bar on the laptop renders as today.
- The exact look of dots and chips within the theme tokens; the mockups
  from the brainstorming (zen, `.superpowers/brainstorm/`) are the
  reference.
- Icon lookup details for the window title.
- Testing: `~/.config/quickshell` is a nix-store symlink, so the working
  tree never reaches the live shell by itself. A second instance would
  duplicate the notification server, the Edge dashboard and the Osd MIDI
  listener, so the test instance briefly replaces the live one: stop the
  live shell, run `qs -p <working tree>`, start the live shell again
  afterwards. (My call.) Induce each chip: mute the source with `wpctl`,
  stop replay through gsr-ui, write the clips status file by hand, point the
  NixOS script at fake paths through environment variables, use a fake token
  command for HetrixTools. Show Paul screenshots before anything is deployed;
  he tests interactively and decides about the rebuild.
