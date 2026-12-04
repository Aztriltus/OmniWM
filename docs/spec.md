# Spec

What ZmniWM does, feature by feature. This is the target behaviour. Any implementation that behaves this way meets it. Each feature carries a status: **Built** (works today), **Changing** (works today, differently) or **Planned** (not built).

## Product

ZmniWM is a window tiler for one Mac used with one screen at a time: either the MacBook's own display or a single external display. Windows sit side by side on a horizontal strip that is wider than the screen and scrolls. A new window always lands next to the one in focus at a sensible width for the screen in use. The product is opinionated: it decides widths, rows, gaps and gestures itself and offers almost nothing to configure.

It is judged on these outcomes:

1. A new window lands where the user expects, at a width that suits the current screen, with no manual step.
2. Switching between the external display and the MacBook screen gives back the arrangement last used on that screen.
3. Every width the user can reach is a clean fraction of the screen: halves, thirds or quarters, as chosen for that screen.
4. Reorganising many windows takes one gesture to zoom out and one drag per window, and the result is visible before the drop.
5. A floating window is never lost behind tiled windows.
6. Everything fits in about a dozen fixed shortcuts and six settings.

## Scrolling columns

Status: **Built**

- Tiled windows form columns on one horizontal strip per screen. The strip scrolls so the focused column is always on screen.
- A new window opens in a new column directly to the right of the focused column.
- The user focuses a window by clicking it, by scrolling the strip to it, or by picking it in Overview. There are no keyboard shortcuts for moving focus.
- The user can reorder columns.
- The gap between windows is fixed.
- Layout changes animate.
- The user can undo and redo layout changes: moves, width changes, full width and tabs. Fullscreen, floating and Overview are not undo steps.

## Scrolling the strip

Status: **Built.** Confirmed by the owner on 2026-12-04: flick and slow drag both work well

- A fast three-finger flick sideways moves the strip by exactly one column in that direction, however hard the flick, and rests that column against the left edge.
- A slow three-finger drag moves the strip with the fingers for as long as they stay down, across any number of columns. On release the strip settles on the nearest resting place.
- Every column narrower than the screen has three resting places: against the left edge, centred, and against the right edge. A full-width column has one.
- The first and last columns can rest centred, with the desktop showing beside them. Dragging beyond that resists and springs back.
- Switching to an app, or picking a window in Overview, scrolls its column to the centre when it is narrower than the screen. Clicking a window only scrolls as far as needed to show it fully.
- A resting place holds: the strip does not drift back to an edge when windows open, close or resize elsewhere.

## Rows and tabs within a column

Status: **Built**

- A column can hold several windows stacked as rows. The user can move a window into the neighbouring column, out into its own column, or up and down within a column.
- A column can instead show its windows as tabs, one visible at a time.
- On a screen whose profile allows 2 rows, a new window goes under the focused window until that column has 2 windows. The next new window opens a new column to the right.

## Widths

Status: **Built.** The owner confirmed on 2026-12-04 that new windows open at exactly the opening width

- Each column has a width that is a share of the screen, not a pixel size.
- The user can step a column through the current screen's widths, wider or narrower.
- The user can toggle a column to full width and back, and toggle a window to fullscreen and back.
- The user can drag a window's edge to resize its column. On release the column settles on the nearest of the current screen's widths.

## Screen profiles

Status: **Built**, defaults only; the controls to change them are planned

The product recognises which kind of screen is in use. For each kind, the user decides three things:

- **How the screen divides:** any combination of halves, thirds and quarters. Together they give the widths a column can take on that screen. Halves and thirds give 33 / 50 / 66 / 100; adding quarters gives 25 / 33 / 50 / 66 / 75 / 100. At least one must be chosen.
- **Opening width:** which of those widths a new window opens at.
- **Rows:** 1 or 2. With 2, a new window goes under the focused one until that column has two, then a new column opens.

| Profile | Recognised as | Divides into (default) | Widths | Opening width (default) | Rows |
| --- | --- | --- | --- | --- | --- |
| Laptop | The MacBook's own display | Halves, thirds | 33 / 50 / 66 / 100 | 100 | 1 |
| External | An external display of ordinary width | Halves, thirds | 33 / 50 / 66 / 100 | 50 | 1 |
| Large | An external display with a very wide working area, such as a 4K screen at its smallest scaling | Halves, thirds | 33 / 50 / 66 / 100 | 33 | 2 |

The user does not choose a profile. Rows default to 2 on Large and 1 elsewhere.

Cycling a column wider or narrower, dragging its edge, and opening a new window all use the same set of widths for the screen in use.

## Remembering the arrangement per screen

Status: **Built**, not yet tried with a real screen switch (the owner will try it later)

- Each screen keeps its own arrangement: column order, column widths, which windows share a column, tabs, and the desktop tile with the position of each floating window in it.
- When the screen in use changes, every window that is still open returns to the place it had on that screen.
- A window opened since that screen was last used is placed with that screen's defaults. A window closed since then is dropped.
- The first time a screen is used, the arrangement is derived from the other screen's: column order is kept, widths become that profile's opening width, and columns are split into single rows when the profile allows only 1 row.
- Arrangements are remembered while the product is running. They are not kept across quitting it. The one exception is the desktop tile's width.
- Only one screen is tiled at a time. If two are active, the main one is tiled.

## Overview

Status: **Built and accepted.** The owner confirmed on 2026-12-04 that it feels good, that the pictures fill their cards with no gap, and that typing to filter works. Speed and the sharp first frame are confirmed by the app's own measurements

Overview is the main way to reorganise windows, not a side feature.

- A three-finger swipe up zooms out to show every window on the strip at once. The zoom follows the fingers continuously and can be reversed mid-swipe. A three-finger swipe down, or picking a window, zooms back in.
- Windows stay sharp at every moment: at rest, during the zoom, and while being dragged. Their content is live.
- Every window is visible at once. Nothing scrolls. The strip is fitted to the screen and wraps onto more lines, in order, when there are many columns.
- Each window is shown as its picture, darkened, with its app icon large in the centre. The picture is never see-through. The window under the pointer shows at full brightness with its title.
- Dragging a window shows the outcome, not a marker. As the window is dragged, the other windows move to exactly where they would end up if it were dropped there, and the dragged window takes the size it would get. Dropping commits what is shown. Dragging back or cancelling returns everything to where it was.
- A drag can: reorder columns, put a window into a column as a new row, pull a window out into its own column, and move a window into or out of the desktop tile.
- While dragging, an empty slot the size the window will take marks where it will land, and the other windows make room for it. The slot stays where it is until the pointer clearly moves onto another window or gap, so the arrangement never flips back and forth under a still pointer.
- Moving over the left or right part of another window puts the slot beside it as a new column. Stacking above or below takes the pointer onto the top or bottom band of that window.
- Motion keeps up with the fingers at the screen's refresh rate, with no visible stutter when many windows are open.
- The user can also type to filter windows by name and pick one to focus.
- Opening Overview never takes keyboard focus away from the app in use. While it is open, key presses go to Overview and not to that app.


## Mouse and trackpad

Status: **Built**

- Dragging a window by its title bar reorders columns live.
- Dragging a window edge resizes its column (see Widths).
- Double-clicking a title bar toggles full width.
- A three-finger sideways swipe scrolls the strip (see Scrolling the strip).
- Holding a modifier while turning the mouse wheel scrolls the strip.

## Floating windows and the desktop tile

Status: **Built.** Confirmed by the owner on 2026-12-04: windows keep their place and travel with the tile, clicking selects the tile, dragging its edge resizes it and keeps its left edge in place, the resize cursor shows over the edges, it keeps its width in use and after a restart. Open: screen switches not yet tried

- Every floating window that stands on its own lives in one tile on the strip, the desktop tile, however it came to float. Inside it the user moves and resizes each floating window freely.
- The desktop tile behaves like any other column: it has a width from the same presets, can be resized by dragging, reordered and scrolled to. No tiled window ever covers it, so a floating window cannot end up behind tiled windows.
- A floating window keeps its place in the tile exactly: scrolling the strip away and back returns it to the same spot. Only dragging it with the pointer, or the app resizing its own window, changes that place.
- A floating window stays inside the desktop tile. When the tile is resized or the screen changes, its windows keep their relative positions and are pulled back inside if they would fall outside.
- Focusing a floating window scrolls the strip to the desktop tile.
- The desktop tile is always on the strip, even when it holds no windows.
- Dragging the left or right edge of the tile's frame resizes the tile; on release it settles on the nearest of the screen's widths.
- Clicking the empty part of the tile selects the tile. The frame shows the selection, and the width and move shortcuts then act on the tile. A click there never hides the other windows.
- On the desktop the tile is marked by a thin rounded frame with the wallpaper showing through it and nothing else. Floating windows rest inside the frame; one released outside it is pulled back in.
- The user can switch a window between floating and tiled, and list apps whose windows always float.
- Only windows attached to another window stay out of the tile and over their parent: sheets, and dialogs and panels that belong to a parent window.
- A new strip starts with the desktop tile as its first column at the screen's opening width. The tile's width is remembered for each kind of screen, including across quitting the app. While it is empty, it can be moved and resized from Overview.
- Known apps have a minimum tiled size so they are never squeezed below what they can draw.


## Shortcuts

Status: **Built.** Confirmed by the owner on 2026-12-04.

- Every shortcut is one modifier combination plus a single key. The default combination is Control+Command. The user sets the combination once and all shortcuts follow it. It can use Control, Option and Command, not Shift.
- Shift plus an arrow moves the column or window in that direction.
- There are about a dozen shortcuts and their keys are fixed. None of them moves focus.
- Shortcuts can be paused and resumed.

## Settings

Status: **Built.** Confirmed by the owner on 2026-12-04 ("look good for now"); showing only connected screens was added the same day and is not yet tried.

| Setting | Options | Default |
| --- | --- | --- |
| Start at login | on / off | off |
| Shortcut modifier | any combination of Control, Option and Command | Control+Command |
| How the screen divides, for each kind of screen | any of halves, thirds, quarters | halves and thirds |
| Opening width, for each kind of screen | any of that screen's widths | Laptop 100, External 50, Large 33 |
| Rows, for each kind of screen | 1 or 2 | Large 2, others 1 |
| Apps that float | list of apps | empty |

The per-screen options appear only for the kinds of screen connected right now (with no screen connected, the kind being tiled). They update as screens are connected or disconnected, and the options for kinds that are not shown are kept.

Everything else is decided by the product: gap size, animation, trackpad gestures, and shortcut keys.


## Menu-bar menu

Status: **Built and confirmed** by the owner on 2026-12-04: selected state, width choices, rows and Re-tile all

- The menu names the kind of screen in use and lets the user change that screen's options on the spot: how it divides, the opening width, and rows. Selected options are shown in the accent colour.
- Re-tile all rearranges every tiled window to those options at once: one column per window at the opening width, stacked to the chosen rows, keeping the current order. Floating windows are left alone. It is one undo step.
- Changing how the screen divides moves any column on a width that was just turned off to the nearest remaining width.
- The menu also pauses and resumes tiling, opens settings, and quits.
- It carries no explanations, version number or links.

## Not in the product

Removed on purpose. See the decision log before bringing any of these back.

Workspaces of any kind · focus that follows the mouse · moving the mouse to the focused window · keyboard shortcuts for moving focus · more than one tiled screen at a time · the tree-splitting (BSP) layout · the desktop bar, island and widgets · command palette and app launcher · drop-down terminal · window switcher · clipboard history · hiding menu-bar icons · app colour theming · keep awake · scratchpads and window marks · keyboard modes · media keys · window borders · scripting, the command-line tool and outside control · automatic updates · settings for anything the product decides itself.

Status: **Built**. All removed on 2026-12-03.

## Privacy and data

- Needs Accessibility and Input Monitoring permission to move windows and read shortcuts. Overview needs Screen Recording permission to show windows.
- The screen is captured only while Overview is opening, open or closing, to draw the windows. Nothing is captured at any other time, nothing is stored, and the system's recording indicator is off whenever Overview is closed. While tiling is on (and Low Power Mode is off), a low-rate picture of the screen is kept so Overview opens sharp, so the menu bar's screen-recording indicator stays on.
- Settings stay on the Mac. Nothing about windows or apps leaves it.
- The product makes no network requests.

## Quality bar

- The project's own test suite passes after every stage of the strip-down.
- A screen switch restores the arrangement with no window left off screen.
- Overview keeps up with the screen's refresh rate while zooming and dragging. Target at 120 Hz: 95th percentile frame at or under 8.3 ms, no frame over 16.7 ms, and a sharp picture on the first frame. Measured in real use on 2026-12-04 at 14:46 (three sessions, 8 windows): median and 95th percentile 8.3 ms for both opening and closing; first sharp picture after 3 to 10 ms; one 20.8 ms frame per session; no capture left running after close. Earlier the same day the 95th percentile was 20 to 33 ms and the first sharp picture took 150 ms or more.
- No baseline numbers yet. The first full test run on the fork has not been done.

## Known issues

- Open question: a screen turned to portrait keeps its vertical strip today (through `Monitor.autoOrientation`). Should it stay vertical or be pinned horizontal?
- Overview drops about one frame per session. Measured in the owner's real use on 2026-12-04 at 14:46 (three sessions, MacBook display at 120 Hz, 8 windows): one frame of 20.8 ms in each, against a target of none over 16.7 ms. In most of them the app's main thread was idle, so the delay is outside the app; two single samples were in the app's own work at the start of a close (moving windows, and laying out the desktop tile's frame).
- The owner tried the build on 2026-12-04 and reported problems without detail yet; treat features marked "not yet tried" as unverified.
