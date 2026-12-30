# Desktop chrome on the Edge, cover accent across the shell, drop-down launcher

**Date:** 2026-12-30
**Status:** draft, waiting for Paul's approval

## Why

On the desktop, the top bar of the main monitor is 3840 px wide and about
3000 px of it are empty. Since the status-chip change of 2026-12-19 it only
carries workspace dots, a window title, the usage figures, the tray and a
clock. The Edge display below the main monitor already shows the clock, the
stats and the music. The main monitor is an OLED panel, and the dots, tray and
clock sit in the same place for hours.

Paul looked at three directions as mockups and chose to combine two of them:
move what is left of the bar to the Edge, and let the colour of the playing
cover run through the whole shell. He also asked for the rofi launcher to drop
down from the top edge, and for the lit windows of the two lookout towers in
the wallpaper to take the accent colour.

The same pass removes four things that look unfinished today:

- Frame, wallpaper gap and window border form three nested outlines. The
  wallpaper is light at the top, so the gap reads as a grey ring.
- kitty is 80 % opaque while every other surface is opaque, and the wallpaper
  shows through the editor as a blotch.
- Tray icons are full colour and the power icon is red, although the theme
  reserves red for critical states.
- A light cover turns the whole Edge dashboard grey.

## Goals

1. On the desktop with the Edge connected, the main monitor has no bar. The
   frame runs around all four sides and nothing else is lit in the normal
   state.
2. Status chips become lights in the top frame, with a label that drops out of
   the frame when a state begins.
3. The Edge dashboard carries what the bar carried: workspaces, tray, usage,
   the entry to the control center, power.
4. The accent follows the playing cover everywhere the shell draws an
   accent, including the active window border, rofi, hyprlock and the tower
   windows in the wallpaper.
5. The cover backdrop stays under the whole dashboard, with a ceiling on its
   brightness for light covers.
6. The rofi menus drop down from the top edge.
7. The four cleanups listed above.
8. The `mocha` and `liquidglass` variants go. Zen is the only look.

## Non-goals

- The bar on the laptop, and on the desktop without the Edge, keeps its
  layout. It gets the monochrome tray, the grey power icon and the moving
  accent. The cleanups that are not about the bar (window seam, kitty,
  hyprlock, drop-down launcher) apply there too.
- No launcher rewrite in Quickshell. rofi stays, with the patched inline
  calculator.
- kitty, nvim and GTK keep teal.
- The Radiant Lyrics values in `KawarpBackdrop.qml` stay as they are.
- The stats and music overlays stay unreachable on the desktop, as they have
  been since 2026-12-19.

## Anti-goals

- Anything lit on the main monitor in the normal state besides windows and
  wallpaper.
- A light nobody can read: every active light has its label visible on the
  Edge for as long as it is on.
- An accent that can be mistaken for the alert red.
- Flicker or repeated work on a track change: the accent changes once per
  cover, Hyprland gets one `hyprctl eval`, the files for rofi and hyprlock
  are written once.
- Extra frames under a fullscreen game. Layers on the main monitor are hidden
  while it is fullscreen, and nothing on it animates then.
- A bar function that can no longer be reached. The table under "Where the
  bar's parts go" is the checklist.

## Constraints

- One config for desktop and laptop. `edgeMode` (Edge screen present, not the
  laptop) already exists and is reactive; unplugging the Edge has to bring the
  bar back in the running session.
- Fullscreen and output loss on the main monitor are handled in `shell.qml`
  (`mainFullscreen`, `mainClosed`). Everything new on the main monitor hangs
  on `mainHidden` like the bar and frame do today.
- Hyprland is changed at runtime through `hyprctl eval` with `hl.config`
  (see the comment in `Theme.qml`). The static values in
  `home/program-configs/linux/hyprland.nix` in the nixos repo have to equal
  what `Theme.qml` applies for that host's normal state.
- A workspace rule beats `general.gaps_*`, so runtime changes do not reach
  workspaces with their own gaps (`hosts/desktop/hyprland-monitors.nix`).
- rofi cannot draw concave corners and `highlight` cannot take a variable.
  The `launcher` wrapper in the nixos repo passes only the mode through.
- UI text is English.
- The dotfiles repo is public: no keys, no account names.
- Work spans two repos: dotfiles (QML, shaders, rofi, scripts) and nixos
  (Hyprland, kitty, hyprlock).

## Approaches

**Bar.** A: keep the structure and only clean up. B: the Edge is the bar.
C: the cover colours the shell. Paul chose B and C together, with A's
cleanups inside. A alone would have left the empty bar empty.

**Backdrop for light covers.** Unchanged, or with a brightness ceiling. Paul
chose the ceiling.

**Launcher.** rofi with a new layout and a Hyprland layer animation
(chosen). A Quickshell launcher would merge with the frame like the labels
do, but it is its own project and would lose the patched calculator, the
emoji mode and the window mode. A black sheet fused with the frame was
mocked up and Paul rejected the black; he wants today's translucent surface.

**Where the accent comes from.** `CoverArt.qml` already computes an accent
from the cover (`accentOf`) and the dashboard already follows it
(`dash.accent`). The design promotes that value to the theme. A second
extraction through `ColorQuantizer` in OKLCH was considered and dropped:
the existing one works and Paul has lived with its colours on the Edge.

**Theme variants.** The first draft kept `mocha` and `liquidglass` untouched
on the main monitor, which would have put every new part into `Theme.qml`
twice and shown workspaces and tray on the Edge next to a bar that has them.
Paul no longer uses the two variants and dropped them on 2026-12-30.

**Tower windows.** Quickshell draws the wallpaper and a fragment shader
swaps the hue of the teal pixels (chosen). Re-rendering the PNG per track
and handing it to `awww` would also colour the lock screen, but it costs an
image encode on every track change and cannot follow the transition.

## Design

### Main monitor

**Frame.** With `edgeMode`, the top strip of `Frame.qml` replaces the
bar: 10 px on all four sides, four concave viewport corners. The frame is
black (`#000000`) in this mode, because on the OLED that means pixels that
are off. Without the Edge it stays Mantle, where bar and frame are one
surface. (The black is my call. Paul saw it in the mockups and objected to it
only for the launcher.)

**Windows.** One seam instead of three outlines: windows sit 6 px from the
frame and 6 px from each other, the inactive border is fully transparent,
the active border is the accent at 2 px, rounding is 10 so it is concentric
with the viewport radius of 16. In numbers: `gaps_out` 16 on framed sides,
`gaps_in` 3, and at the top 16 with the frame or 6 below a bar that has its
own exclusive zone. Workspace 4 drops its own gap override so it follows
these values; today its windows touch the frame. Workspace 3 on the top
monitor keeps its rule.

**Lights.** Each active `StatusSource` is a segment in the top frame strip,
centred as a row, in its tone colour. The `neutral` tone is Subtext0 here
instead of the accent, so lights never follow the cover. When a source
becomes active, a label (icon and text) drops out of the frame below its
segment for about four seconds, on the black `ZenPanelSurface` with concave
fillets, then retracts. Sources that only live for a moment keep the label
for their lifetime. Hovering or clicking a light drops its label for as long as the pointer
stays on it (added 2026-12-31); the click actions move to the Edge (below). Segment size and spacing are the builder's call.

**Two materials.** Black is the bezel: the frame and the small labels that
come out of it. Everything larger that opens on the main monitor is a
sheet of today's panel surface (Mantle, slightly translucent, blurred),
which hangs off the frame with a straight edge and no fillets. That is the
launcher, the control center (`SidePanel.qml`, off the left frame, starting
below the top frame) and `ClaudeOverlay` (centred under the top frame).
With a bar instead of a frame, bar and panels stay one Mantle surface with
their fillets, as today. (My call, following what Paul chose for the
launcher. The fallback is in the note at the end.)

**Other layers.** Notification popups move up to sit below the top frame.
The OSD and the overview do not change.

### Edge dashboard

The dashboard keeps the cover backdrop under everything and the translucent
cards. Four columns, left to right, as in the mockup
(`.superpowers/brainstorm/2992922-1798643507/content/b-plus-c.html`,
tab "helle Cover gedeckelt"; a local file that is not in the repo). The
mockup is older than some decisions here, and where the two differ this
text wins:

1. Clock and date. A status row with the active chips: same sources, texts
   and click actions as the chips in the bar today. Its height is reserved
   so nothing jumps when a chip appears. A week strip, Monday to Sunday,
   with today in the accent; the month calendar goes. A usage card with the
   three figures the bar shows today, as rows with a label, a bar and the
   percentage: Claude week, Antigravity 5 h and week, aggregated
   the way `claudePercent` and `agyPercent` do it and coloured by severity.
   The full list stays in `ClaudeOverlay`, which a tap opens on the main
   monitor. A tray card with the tray icons and the power button.
2. Workspace map: one rectangle per monitor, stacked in their physical
   order and scaled to their resolution. Each shows its workspaces side by
   side. The visible workspace shows its windows at their real proportions,
   the others their number. The focused monitor has an accent outline and
   the focused window is filled with the accent. A tap focuses that
   workspace. Special workspaces that hold windows appear as pills below
   the map and a tap toggles them. `Overview.qml` already lays out windows
   per workspace and is the place to borrow from.
3. The four stat cards, smaller, with their four colours. Eight touch
   buttons in two rows: DND, Awake, Screenshot, Overview, Music, Lock,
   Panel (opens the control center), Search (opens the launcher). The Theme
   button goes with the variants.
4. Now playing and lyrics, as today. Without synced lyrics the cover grows
   into the free area instead of the "No synced lyrics" line.

Tray icons are drawn in one colour (Subtext0) and show their own colours
while hovered or pressed, on the Edge and in the bar. The power icon is
Subtext0.

The Edge is a touch screen and the pointer can reach it too. A tap or left
click on a tray icon activates it; a long press or right click opens its
menu on the Edge. Whatever an Edge control opens for the keyboard opens on
the main monitor: the launcher from Search, the power menu, a special
workspace from its pill. A tap must not leave the keyboard focus on the
Edge.

### Where the bar's parts go

| Bar today | With the Edge |
|---|---|
| Workspace dots | Workspace map on the Edge |
| Menu button | Panel button on the Edge |
| Search button | Search button on the Edge, and the key binding |
| Window title with app icon | Dropped |
| Claude and Antigravity usage | Usage card on the Edge |
| Status chips | Lights in the frame, status row on the Edge |
| Tray | Tray card on the Edge |
| Clock | Already on the Edge |
| Power | Tray card on the Edge |

### Data without a bar

Stats, MPRIS, cava and the usage polling live in `Bar.qml`, and the
dashboard reads them from `mainBar`. They move into non-visual singletons
that the bar and the dashboard both read, and the bar is only created when
it is shown. How to cut the singletons is the builder's call.

### Accent

`Theme.accent` follows the cover: the value `CoverArt.accentOf`
computes, while a player has art and the cover has enough vivid pixels;
otherwise teal `#94e2d5`. The computation moves out of the dashboard's
cover item into one shared place, so the laptop has it without a dashboard
and the Edge and the rest of the shell cannot drift apart. The dashboard's
accent today starts changing together with the cover's crossfade; that
timing stays.

One change to the colour itself: a hue within about 20° of the alert red
(`#f38ba8`) moves to the nearer end of that band, towards peach or towards
pink. This also changes what red covers do on the Edge today. The 1 %
threshold for "no vivid colour" stays, so a white cover with a few red
details keeps teal. (The mockup showed such a cover turning peach. That
was wrong about the existing behaviour, and I would leave the threshold
alone.)

What follows the accent:

- on the Edge, everything that follows `dash.accent` today, plus the map
  and the week strip
- the active window border (one `hyprctl eval` per change)
- the parts of the bar that are teal today (`statIcon`, `wsActiveBg`), for
  the laptop
- rofi: selection, search glyph, match highlight, active tab
- hyprlock: clock, greeting, input outline, cover border. The outline loses
  its sky-to-teal gradient.
- the tower windows in the wallpaper

rofi and hyprlock are separate programs that read their colours at start.
`Theme.qml` writes the current accent into two small files under
`~/.local/state/quickshell/`, one rasi and one hyprlock conf, at start and
on every change, and the rofi theme and `hyprlock.nix` include them. Both
programs must still start when a file is missing. File names and the
fallback are the builder's call.

### Tower windows in the wallpaper

Quickshell draws the wallpaper on every screen that shows it, in a
layer between `awww`'s wallpaper and the windows. A fragment shader passes
the image through and, for pixels that are both saturated and near teal in
hue, replaces the hue with the accent's and keeps their lightness, so the
glow around the panes changes with them. The rest of `firewatch-zen.png` is
grey-violet and stays untouched. With no cover, the accent is teal and the
image looks as it does today.

The layer on the main monitor follows `mainHidden`. `awww` keeps showing
the same file underneath, so nothing flashes when the layer is hidden. The
lock screen blurs the stored PNG, so its glow stays teal. (My call:
not worth an image encode per track.)

### Backdrop ceiling

`shaders/kawarp-output.frag` gets one more step after its grading: a soft
ceiling on luminance. Below the knee nothing changes, so covers that are
dark enough render exactly as before. Above it, values are compressed so
that a white cover ends up about as dark as a mid-tone one. Starting
point: knee at a relative luminance of 0.02, ceiling at 0.03, tuned by eye
against the mockup. The ceiling is its own property next to the Radiant
values, marked as ours.

### Launcher and the other rofi menus

The rofi window is anchored to the top centre instead of the screen
centre, 680 px wide as today, with today's surface (`#181825eb`, blurred by
Hyprland), square top corners and 20 px at the bottom. On the monitor with
the frame it starts directly below the top frame, below the bar where there
is one, and at the screen edge on a monitor with neither. Quickshell knows
which monitor has focus and what it shows there, and can put the offset into the generated rasi file. If that
turns out fragile, starting at the screen edge everywhere is acceptable.

It slides in from the top through a Hyprland layer animation for the `rofi`
namespace, set statically in the nixos repo.

This covers everything that loads the shared layout: launcher, emoji, the
clipboard picker and the power menu. `powermenu.sh` loads the mocha theme by
a fixed path today and switches to the one remaining theme.

### Removing the variants

With one look left, the variant switch and everything that only served the
other two go:

- in `Theme.qml`: the variant property, its state file, `toggle`, the IPC
  handler in `shell.qml`, the glass and mocha values of every token, and
  the Hyprland restore string with its handling of the border loops
- in the bar: the classic workspace pills, island borders and separators
- `scripts/theme-switch.sh`, the Theme touch button, and the key binding
  for the theme menu in the nixos repo
- `catppuccin-mocha.rasi` and the theme symlink under
  `~/.local/state/quickshell/`; rofi loads the remaining theme directly
- the two other wallpapers
- in the nixos repo: the gradient border, glow and the `borderangle` and
  `glowangle` loops, which only the other variants switched on

The values `Theme.qml` pushes to Hyprland at runtime shrink to what really
changes while the session runs: the top gap (frame or bar) and the border
colour. Everything else becomes static in `hyprland.nix`. Whether the
tokens keep "zen" in their names is the builder's call.

### Cleanups

- kitty: `background_opacity` 0.92 on Linux. The Hyprland blur is raised
  only if wallpaper shapes are still recognisable through it.
- Tray and power icon colours, as described under the Edge.
- hyprlock outline, as described under the accent.
- The window seam, as described under the main monitor.

## Left to the builder

- How to split `Bar.qml` into singletons, and file names for the generated
  accent files.
- Sizes and spacing of lights, labels and the cards on the Edge. The
  mockup is the reference for proportions.
- The exact hue and saturation bounds of the wallpaper shader and of the
  red band.
- Whether `awww` still needs to run once Quickshell draws the wallpaper.
- The order of work across the two repos.

## Verification

Run from the repo with `qs -p ~/git/dotfiles/.config/quickshell`, and take
screenshots with grim.

1. Normal state on the desktop: only the frame on the main monitor; the
   Edge shows the new layout.
2. Each chip source in turn: light appears, label drops and retracts, the
   chip shows on the Edge, its click action works there.
3. Track changes across a dark, a light, a grey and a red cover: accent on
   the Edge, window border, map, rofi, hyprlock and tower windows agree;
   `hyprctl getoption general:col.active_border` shows the accent; the
   grey cover gives teal; the red one is outside the red band.
4. Backdrop: the backdrop moves and dithers, so two screenshots never
   match pixel for pixel. Measure luminance instead: a dark cover's mean is
   the same before and after the shader change; a white cover stays under
   the ceiling.
5. Fullscreen game on the main monitor: nothing of the shell is mapped
   there, and a track change does not add frames.
6. Unplug and replug the Edge: the bar returns and leaves; gaps follow.
   DPMS wake of the main monitor: the frame comes back.
7. No reference to the removed variants is left in either repo, and
   `qs ipc call theme toggle` and the theme key binding are gone. After a
   Quickshell restart and after a Hyprland reload the gaps, rounding and
   border are the same.
8. Laptop: the bar layout is unchanged; the accent follows the cover; the
   window seam, kitty and the lock screen match the desktop; the launcher
   drops from below the bar.
9. Launcher, emoji, clipboard picker and power menu each drop from the
   top, on the framed monitor and on one without a frame.
10. Touch on the Edge: tap and long press on a tray icon; Search and a
    special-workspace pill open on the main monitor and typing works
    straight away.

## Note on the black frame

The frame is black only where it replaces the bar. If black on the main
monitor turns out wrong in use, the fallback is one token: the frame goes
back to Mantle, labels and sheets become one surface with it again, and the
fillets return.
