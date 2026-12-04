# Decisions

Why ZmniWM is the way it is. Each entry: the decision, the reason, and what was turned down. When a later decision covers the same thing, the older row is marked **Superseded YYYY-MM-DD** and kept. **The newest row on a topic wins.**

Sources: Claude Code sessions from 2026-12-03 (the fork's first session). No earlier chat history exists for this project in Claude Code, Codex or Cursor. Upstream OmniWM history is in git, not here.

Rows marked *(default)* were chosen by Claude and not yet confirmed by the owner. They are listed again under Open questions.

## Scope and goals

**Where it stands:** A hard fork of OmniWM cut down to the scrolling-column tiler the owner uses. It is opinionated: the product decides, the user configures almost nothing. Tabbed columns stay and Overview becomes a first-class feature. Everything else optional goes.

**Replaced:** none

<details>
<summary>8 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **Hard fork. No more upstream merges.** | Owner: "Yes, hard fork". Deleting most of the code makes merging upstream impractical anyway. | Staying mergeable by hiding features behind settings instead of deleting them. |
| 2026-12-03 | **Strip to the features the owner uses.** | Owner: "strip this open source project to just the features I use, make the keyboard shortcuts more UX friendly, and strip down the settings dramatically". | Keeping unused features switched off. |
| 2026-12-03 | **Keep tabbed columns and Overview.** | Owner picked both when asked which extras they use. | Dropping them with the other extras. |
| 2026-12-03 | **Drop the drop-down terminal and the command palette.** | Owner did not pick them. The terminal brings an embedded Ghostty build and a nix setup step; the palette brings most of the shell runtime and the launcher. | Keeping either. |
| 2026-12-03 | **Opinionate instead of customising.** | Owner: "We should strip and opinionate rather than making it customisable". | Offering a setting wherever upstream had one. |
| 2026-12-03 | **Design bar for everything built:** progressive disclosure, few words, ease of use first, smooth animation, and the lowest-level macOS primitives that are stable. | Owner's goal for the build: "progressive disclosure, no slop, less words prioritise ease of use, performant, smooth animations and low-level primitives as close to macOS as possible for stability". | Feature-rich screens; explanatory copy; private or fragile system calls where a stable one exists. |
| 2026-12-03 | **The drop-down terminal and its embedded Ghostty build are removed first, ahead of the planned order.** | The app cannot be built without that binary, which needs nix, and nix is not installed. The feature was already decided out. | Installing nix to build a feature that is being deleted. |
| 2026-12-03 | **Superseded 2026-12-03: deletion went first.** Each later build and subagent is cheaper on the smaller codebase, and the test target could not compile until the shell tests were gone. Build the new behaviour before deleting anything. *(default)* | The new behaviour is small and useful at once; deletion is the risky part and is easier to check against a working app. | Stripping first, then building on the smaller codebase. |

</details>

## Workspaces

**Where it stands:** No workspaces anywhere the user can see or reach. Internally one hidden workspace remains because the layout is keyed by it.

**Replaced:** none

<details>
<summary>2 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **Remove workspaces totally: no bar, no shortcuts, no settings.** | Owner: "The whole point is to just tile on a single screen or the other connected display. No workspace bar, no shortcuts around that so remove it totally". | Keeping workspaces but hiding the bar. |
| 2026-12-03 | **Keep one hidden workspace internally; do not remove the type.** *(default)* | The workspace id is the primary key of layout, focus and restore state, referenced in about 420 source files and 260 test files. Removing it changes nothing the user can see. The settings already accept a single workspace. | Ripping the workspace type out of the code. |

</details>

## Screens

**Where it stands:** One screen is tiled at a time. The product recognises Laptop, External and Large screens and gives each three settings: how it divides (any of halves, thirds, quarters), the width a new window opens at, and rows per column (1 or 2).

**Replaced:** profiles described by width percentages → by columns across (2026-12-03) → columns plus opening width, with steps derived from columns (2026-12-03) → halves / thirds / quarters checkboxes plus opening width (2026-12-03) · rows fixed per kind → rows a setting (2026-12-04)

<details>
<summary>13 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **Assume one screen at a time; drop multi-screen features.** | Owner: "I never extend the display, only use 4k or macbook monitors 1 at a time so we could simplify the logic". | Keeping commands and settings for several screens. |
| 2026-12-03 | **Recognise the kind of screen automatically and set presets to suit.** | Owner: "It should automatically know if we're using a big screen vs laptop screen vs smaller display, and adjust the presets accordingly". | One preset list for all screens (today's behaviour); the user picking a profile by hand. |
| 2026-12-03 | **On a large screen, fill the column first:** a new window goes under the focused one until the column has 2, then a new column opens. | Owner chose it. | New column first with stacking only by hand; a fixed 2 by 2 grid that scrolls a page at a time. |
| 2026-12-03 | **Remember the arrangement per screen and restore it per window, in memory.** | Owner: "on display change it should re-tile and remember for the same set of opened windows", then chose per-window restore held in memory. | Restoring only when exactly the same windows are open; keeping arrangements across quitting (left as a possible follow-up, it is a larger piece of work). |
| 2026-12-03 | **Superseded 2026-12-03.** Profile values: Laptop 50/66/100, opens at 100, 1 row. Desktop 33/50/66/100, opens at 50, 1 row. Large 25/33/50/66, opens at 33, 2 rows. *(default)* | Matches the owner's current setup: 33 on the 4K TV, 100 on the MacBook, and "cycling the presets don't cycle to 100" on the MacBook being the complaint. | Not yet discussed. |
| 2026-12-03 | **Superseded 2026-12-03.** Profiles are defined by columns across: Laptop 1, Desktop 2, Large 3 (with 2 rows). A new window is one column wide. Width steps stay as before. | Owner: "Lets make it easier to understand by specifying the number of columns?" The numbers are the earlier widths restated (100, 50, 33). | Describing a profile by a new-window percentage. |
| 2026-12-03 | **Superseded 2026-12-03 for columns across.** Profile values are fixed, not editable. *(default)* | Follows from "strip and opinionate". | Per-profile preset, width and row settings. |
| 2026-12-03 | **Superseded 2026-12-03 in part:** columns is still a setting, but it no longer sets the opening width and steps are no longer fixed lists. Columns across is a setting for each kind of screen (defaults 1, 2, 3). Rows and width steps stay fixed. | Owner, asked whether columns should be fixed or a setting: "Make it a setting". | All profile values fixed. |
| 2026-12-03 | **Superseded 2026-12-03 for how widths are chosen; opening width stands.** Each kind of screen has two settings: columns and opening width. Columns sets the width steps as whole multiples of one column (3 columns: 33 / 66 / 100). Opening width is one of those steps. | Owner: "I expect laptops choosing up to 3 columns to mean 2 settings: Open new windows in X%; Able to cycle 33, 66, 100". Claude had read "columns" as the opening width (1 column = 100%), which was wrong. Defaults Laptop 3 / 100, Desktop 2 / 50, Large 3 / 33 are Claude's. | One number that sets both; fixed step lists per profile. |
| 2026-12-03 | **Widths are chosen with checkboxes for halves, thirds and quarters, combinable, each with an icon.** The widths available are every stop from the ones ticked. Defaults: halves and thirds on every screen. | A single columns number cannot give both thirds and halves; owner asked "how would we show this in a UI to keep both columns 2 and 3 and 4 options without resorting to picking only one of them?" and, shown mock-ups: "checkmark for halves, thirds, quarters seem clear. Just use icons too". | One columns number; a ruler with clickable stops; a list of width bars with a live screen preview (both mocked up, owner preferred the plain checkboxes). |
| 2026-12-03 | **If two screens are active, tile only the main one.** *(default)* | The owner never extends the display, so this only needs to be safe, not good. | Tiling both. |
| 2026-12-04 | **The middle kind of screen is called External, not Desktop.** Kinds are Laptop, External and Large. | "Desktop" also named the tile for floating windows. Owner chose the rename. Earlier rows that say Desktop mean this kind. | Keeping Desktop for both. |
| 2026-12-04 | **Rows per column is a setting for each kind of screen (1 or 2), not fixed.** | Owner, after trying the build: "If I do for my 4K screen, I should expect somewhere to see that I can also have 2 rows, so I would do halves only, with 2 rows, then retile all. And it'll form a grid correctly". | Rows fixed at 2 on Large and 1 elsewhere. |

</details>

## Widths and resizing

**Where it stands:** Widths are shares of the screen. A dragged resize settles on the nearest width enabled for that screen.

**Replaced:** drag snaps to six fixed fractions → to the screen's own widths (2026-12-03)

<details>
<summary>3 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **Superseded 2026-12-03.** A dragged resize snaps to 25 / 33 / 50 / 66 / 75 / 100. | Owner: "Dragging any window will resize that column and snap to the nearest point. Ideally we do 1/3 and 1/4 movements". | Free pixel widths (today's behaviour). |
| 2026-12-03 | **A dragged resize snaps to the widths enabled for the screen in use,** the same set used for cycling and opening. *(default)* | One set of widths per screen is easier to predict than a drag reaching widths the keys cannot. All six are still available by ticking quarters. | Six fixed fractions on every screen. |
| 2026-12-03 | **Store a dragged width as a share of the screen, not pixels.** *(default)* | A pixel width from the 4K screen carries over unchanged to the MacBook, which is the main cause of the broken screen switch. Shares also make per-screen restore simple. | Converting pixels at switch time only. |

</details>

## Shortcuts

**Where it stands:** One modifier combination, set once, plus one key for every shortcut. Default Control+Command. About a dozen shortcuts with fixed keys. None moves focus; Shift plus an arrow moves a column or window.

**Replaced:** Command+Option default → Control+Command (2026-12-03) · focus shortcuts → none (2026-12-03) · about 20 shortcuts → about a dozen (2026-12-03)

<details>
<summary>9 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-04 | **Shortcuts accepted as they are.** | Owner: "Shortcuts are sound, lets keep for now". | n/a |
| 2026-12-03 | **Superseded 2026-12-03.** One modifier combination set once; every shortcut is that plus one key. Default Command+Option. | Owner: "we can just set a hyper key once, and all keyboard shortcuts require that hyper key + something else. I would default to CMD+Option". | Control+Option (Claude's recommendation); Option alone (types symbols, clashes with word jumping); the four-key hyper as the default. |
| 2026-12-03 | **The default modifier is Control+Command.** The set-once rule stands. | Command+Option+arrows switch tabs in Chrome and Safari and Command+Option+I / J / C open browser developer tools; a global shortcut would take those keys. Owner: "How about Command+Control?" | Command+Option; letter keys on Command+Option. |
| 2026-12-03 | **Shift plus an arrow moves the column or window.** | Owner: "This works". Kept after focus shortcuts were dropped, so the arrows without Shift stay free for apps such as Xcode. *(keeping Shift is a default)* | Separate letter keys for moving; arrows without Shift. |
| 2026-12-03 | **No keyboard shortcuts for moving focus.** | Owner: "I don't think I'll use focus. Lets drop that feature too". It also removes the clash with Xcode's back and forward keys. Focus is by click, scroll or Overview. | Control+Command+arrows to focus columns and windows. |
| 2026-12-03 | **Superseded 2026-12-03 by the row above (now about a dozen).** Cut to about 20 shortcuts. | Owner: "make the keyboard shortcuts more UX friendly". The owner has about 30 of 250 bound today and had unbound the Option+arrow focus and move keys. | Keeping the full command list with most unbound. |
| 2026-12-03 | **Shortcut keys are fixed; only the modifier can change.** *(default)* | Follows from "strip and opinionate". | A rebinding list for every shortcut. |
| 2026-12-03 | **Move rules:** Shift+Left/Right moves the column when the window is alone in it, otherwise pulls the window out into its own column on that side. Shift+Up/Down moves within a shared column; a lone window joins the column on its left (top or bottom), or the right one if there is none. *(default)* | One pair of keys has to cover moving, stacking and unstacking. | Separate keys for stacking and unstacking. |
| 2026-12-03 | **The shortcut modifier cannot include Shift.** *(default)* | With Shift in it, undo and redo become the same key and Shift+arrow loses its meaning. Found by code review. | Allowing Shift and reporting the clash. |

</details>

## Overview

**Where it stands:** Overview is a first-class feature and the main way to reorganise. It opens with a three-finger swipe up, shows every window at once without scrolling, marks each with a large app icon over a faded picture, and a drag shows the resulting arrangement before the drop. It opens from a kept, low-rate picture of the screen so the first frame is sharp.

**Replaced:** panning strip → everything fitted in view (2026-12-04)

<details>
<summary>14 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **Overview is first-class and opens with a three-finger swipe up.** | Owner: "I also use 3 swipe up to open the Overview and use that for re-organising. I want that to be first-class feature too". | Treating it as an optional extra. |
| 2026-12-03 | **A drag in Overview shows the outcome, not an insertion marker.** | Owner: "it can behave more like showing the outcome rather than just lines for where its gonna drop". | Insertion lines (today's behaviour). |
| 2026-12-03 | **Overview must be sharp, smooth and built as close to the window system as possible.** | Owner: today's is "blurry, not optimised for trackpad, not intuitive enough to quickly organise"; it "needs to look impressive, smooth, performant, as low level to window manager as possible so it feels native". | Keeping today's small, slow window pictures. |
| 2026-12-03 | **Choose how Overview is built by a measured trial** of two candidates (sharper pictures in a layer above the screen; shrinking the real windows), with 20 windows on the 4K screen. | Owner: "Sounds good". Upstream found the second unstable, so it needs numbers, not opinion. | Picking either without measuring. |
| 2026-12-03 | **Overview keeps the layer-above-the-screen design, built on public capture and animation APIs; shrinking the real windows is not built.** Frame times are logged on every close so real use gives the numbers. | Supersedes the plan to prototype both. The owner asked for stability and primitives close to macOS; upstream had already measured shrinking real windows and found flicker and misdirected clicks, and a subagent cannot run the trial on the owner's screen. Revisit only if the logged numbers miss the screen's refresh rate. *(default; narrows the agreed trial)* | Building both candidates and comparing. |
| 2026-12-04 | **Overview shows every window at once with no scrolling.** The strip is fitted to the screen, wrapping onto more lines when there are many columns, in order. | Owner: "It should not be horizontal scrolling. Everything has to fit there somehow... Since everything is in view, moving the screens around will be simpler". | A zoomed strip that pans sideways (the first rebuild), including its rubber-banding. |
| 2026-12-04 | **Each card shows a large app icon centred over a faded picture of the window,** in the manner of macOS. | Owner: "overlay the app icon in big in the center of the cards with the faded screenshot of each window (try to mimic macOS look)". | Full-strength pictures with the title and icon only on hover. |
| 2026-12-04 | **Measured, not yet good enough:** on the MacBook display at 120 Hz with 10 windows the opening zoom had a median frame of 8.3 ms but a 95th percentile of 16.7 ms and stalls up to 75 ms, and sharp pictures arrived after about 300 ms. One display capture shared by all cards, and no main-thread work during the zoom, are the fix. | First readings from the app's own log during the owner's use. | Per-window full-resolution stills on open. |
| 2026-12-04 | **Dragging a window over another in Overview must offer "put it between" as readily as "stack it".** The side parts of a card mean a new column on that side, with the others moving out of the way; the middle means stacking above or below. | Owner: "Currently it only offers to put under or over in a 2 row kind of grid, not move the tiles out of the way to put them in-between". The only between-columns target was the thin gap, which is a few points wide at Overview scale. | Gap-only targets for a new column. |
| 2026-12-04 | **A drag in Overview reserves a visible empty slot where the window will land, and that slot stays put until the pointer clearly moves onto something else.** Targets are judged against what is on screen now, not the arrangement from before the drag. Putting a window between two others is the main gesture; stacking needs the pointer on the top or bottom band of a card. | Owner, on the first zones: "a little finnicky for dragging a window in between 2... it keeps re-arranging and cycling between correct position, vs top/bottom of another window, vs not putting it in-between. We need to reserve the space somehow?" Cause: zones were fixed to the pre-drag layout while the cards moved, so the pointer kept landing in a different zone from the one shown. | Zones fixed to the pre-drag layout with 30 / 40 / 30 splits and 6 pt hysteresis. |
| 2026-12-04 | **Superseded 2026-12-04 by the next row.** Overview opens from a kept, low-rate picture of the screen (one ScreenCaptureKit stream of the display, at most 4 frames a second, only while tiling is on and Low Power Mode is off), with the one-off display picture as fallback, now asked for when three fingers touch down. Cards move by transform only during the zoom, the panel and cards are kept between sessions, and every stall is named in the log. | Owner's brief for the second performance pass: sharp from the first frame (target under 40 ms; real readings 77 to 269 ms, and the shared picture never used), zero stalls, and a warm cache if the single capture could not be made dependable. The one-off capture's own latency (tens of ms) cannot meet 40 ms however early it is asked for. Costs about 95 MB resident and a screen copy up to 4 times a second while the screen changes; the screen-recording indicator stays on. *(default; the agent's pick under the owner's brief)* | Only fixing the one-off capture's timing; capturing the warm picture at point resolution (half the memory and a blurry first frame). |
| 2026-12-04 | **The screen is captured only while Overview is opening, open or closing. Nothing captures in the background.** The always-ready picture stream and continuous edge pictures are removed. | Owner: "is it expected that zmniwm is always recording the screen endlessly? I see it in my menubar always on". Claude had added an always-on low-rate stream for an instantly sharp Overview and asked about the indicator twice without an answer; the owner's reaction settles it. Cost: the first frames of Overview depend on a capture taken at touch-down. | An always-on low-rate display stream; live edge pictures between sessions. |
| 2026-12-04 | **Resting cards are darkened, not made see-through.** The picture stays opaque under a dark tint so the large app icon stands out; the tint lifts under the pointer. | Owner: "lets not opacity the windows on the overview. I mean like darken so the app icon has better contrast over them". | A picture at 60% opacity with the wallpaper showing through (the first icon cards). |
| 2026-12-04 | **Accepted by the owner:** Overview "feels good now" after the stall, capture and picture-fit fixes. | Owner, on the build of 14:46, alongside measurements of 8.3 ms at the 95th percentile and a sharp picture within 3 to 10 ms. | n/a |

</details>

## Floating windows

**Where it stands:** The desktop tile is a permanent column on the strip. Every floating window that stands on its own lives in it; only windows attached to another window stay with their parent.

**Replaced:** tile appears and disappears → always present (2026-12-04) · only user-floated windows join → every standalone floating window joins (2026-12-04)

<details>
<summary>13 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **All floating windows live in one desktop tile that the user sizes like a column; inside it they move freely.** | Owner: "Sometimes i can't find it since it sits behind the windows. Maybe lets have a desktop tile that house all the floating windows that users can tile that desktop to the size they want, with the floating windows in it freely adjustable". | Floating windows layered over the tiled strip (today's behaviour); a command to raise them. |
| 2026-12-03 | **Dialogs and sheets stay over the window they belong to, not in the desktop tile.** *(default)* | A save dialog that jumps to another part of the strip would be worse than today. | Putting every floating window in the tile. |
| 2026-12-03 | **Superseded 2026-12-04.** The desktop tile appears with the first floating window and goes when the last one leaves. *(default)* | An empty tile wastes strip space. | A permanent desktop tile. |
| 2026-12-03 | **Superseded 2026-12-04.** A window joins the desktop tile only when the user floated it (the float shortcut) or its app is in the floating list and the window would otherwise have tiled.** Everything that floats on its own stays free. *(default)* | Keeps dialogs, panels and utility windows where apps put them. Side effect: a listed app's windows that have no fullscreen button do not join the tile. | Putting every floating window in the tile. |
| 2026-12-04 | **The desktop tile is always on the strip, even when empty.** | Owner: "the desktop tile should be always visible too, I don't see it when I have no floating windows". | A tile that appears and disappears with its windows. |
| 2026-12-04 | **Every floating window that stands on its own goes in the desktop tile,** however it came to float. Only windows attached to another window stay with it: sheets, and dialogs and panels that belong to a parent window. | Owner: "why are some stuff still floating over?... The main point is so we can find all floating windows in the desktop tile". Attached windows are left because a sheet cannot be moved off its window and a save dialog that jumped elsewhere on the strip would be worse. | Only user-floated windows in the tile (the first build); forcing attached dialogs into the tile too. |
| 2026-12-04 | **The desktop tile shows a visible frame on the real desktop:** a thin rounded border with the wallpaper showing through, and floating windows kept inside it. | Owner: "Can we have the desktop tile show a visible container? Maybe like a window of sorts that's just transparent border with the original desktop bg showing from behind it, with the floating windows clipped in it?" Other apps' windows cannot be clipped, so they are held inside the frame and pulled back in when released outside it. | An invisible tile showing only the wallpaper (the first build). |
| 2026-12-04 | **A floating window in the desktop tile is placed exactly like a tiled window: its position is always the tile's position plus its stored place in the tile, and only a real pointer drag or the app resizing its own window can change that stored place.** | Owner, with a recording: "the floating window doesn't stay in its place when scrolling away; it always wants to follow... rethink its implementation to be as low level as possible. Seems hacky now". The first build re-read window positions after its own moves and took them as the user's, so the place drifted on every scroll. | Adopting observed window positions after scrolling. |
| 2026-12-04 | **Clicking the desktop tile selects it.** The click must not fall through to the wallpaper, where macOS answers it by hiding every window. A selected tile shows it and takes the width and move shortcuts. | Owner: "It feels weird that I can't select the desktop tile by clicking it. It just hides everything instead of focusing on that window. I think we can remove that show desktop by hiding everything functionality". Cost: desktop icons lying under the tile cannot be clicked through it. | A click-through frame that leaves clicks to the wallpaper (the first frame). |
| 2026-12-04 | **The app never changes macOS's own "Click wallpaper to reveal desktop" setting.** Clicks on bare wallpaper outside the tile keep the system behaviour. | Owner, offered the change: "Leave macOS alone". | Switching the system setting off on the owner's behalf. |
| 2026-12-04 | **The desktop tile can be resized by dragging the left or right edge of its frame,** settling on one of the screen's widths like any column. | Owner: "the desktop tile should also be resizable". Until now its width could only be changed with the shortcuts or from Overview. | Shortcut-only resizing. |
| 2026-12-04 | **The desktop tile's width is kept across quitting the app, per kind of screen, and a new tile starts at the screen's opening width.** | Owner: "desktop tile still defaults to a weird size. I always have to resize to 50% (its what I set). It only happens when you install the new build". Arrangements are otherwise still forgotten on quit; this one value is small and was being redone by hand at every launch. | A tile that starts at the narrowest width every launch. |
| 2026-12-04 | **Dragging the tile's left edge when it is already at the screen's left grows the tile to the right.** *(default)* | Otherwise the tile grows off screen and nothing visible changes, which is what the owner hit: "it resizes in-place... the desktop tile showed that its 100% width". | Growing off the left edge of the screen. |

</details>

## Settings

**Where it stands:** Five settings on one page: start at login, the shortcut modifier, how each kind of screen divides, its opening width, and apps that float. Per-screen options are shown only for the kinds of screen connected now. The product decides everything else.

**Replaced:** about a dozen settings → three (2026-12-03) → four, adding columns across (2026-12-03) → five, adding opening width (2026-12-03) · all three kinds of screen → connected kinds only (2026-12-04)

<details>
<summary>7 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-04 | **Settings show per-screen options only for the kinds of screen connected now**; with no screen, the kind being tiled. | Owner: "I would expect it to only show the screen we're currently using instead of not-connected screens... if my mac is used with external, it shows both. But if mac is lid closed, then only show the external monitor". | Listing all three kinds always; a "show all" toggle. |
| 2026-12-03 | **Superseded 2026-12-03.** Cut settings from 221 to about a dozen on one page. | Owner: "strip down the settings dramatically so its easier to use". | Hiding advanced settings behind a toggle. |
| 2026-12-03 | **Three settings only: start at login, shortcut modifier, apps that float.** Gap, animation, presets, rows, gestures and shortcut keys are fixed. | Owner, on seeing the dozen: "Settings page need to be much cleaner... We should strip and opinionate rather than making it customisable". The exact three are Claude's reading of that. | A dozen settings including per-profile presets, gap size and trackpad options. |
| 2026-12-03 | **Columns across per kind of screen is the fourth setting.** | Owner: "Make it a setting". | Keeping it fixed. |
| 2026-12-03 | **Opening width per kind of screen is the fifth setting.** | Owner: choosing columns means "2 settings". | Deriving the opening width from columns. |
| 2026-12-03 | **Move settings to a plain file once the settings page is rebuilt.** *(default)* | The current settings file is a script and needs a 73k-line embedded script runtime to read five values. | Keeping the scripted settings file. |
| 2026-12-03 | **Settings are a plain JSON file; the embedded script runtime is removed.** A missing or broken file means defaults and is left untouched until a setting changes. | Settles the open question as defaulted; four stored values do not need a scripting language. | Keeping the scripted settings file. |

</details>

## Scrolling the strip

**Where it stands:** A fast three-finger flick moves exactly one column and lands it against the left edge. A slow drag follows the fingers and settles on the nearest resting place, which can be flush left, centred or flush right. Switching to an app or picking a window in Overview centres its column; clicking a window does not move the strip more than it must.

**Replaced:** none

<details>
<summary>7 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-04 | **A fast flick moves exactly one column, however hard, and lands it flush left.** | Owner: "3 finger swipe fast swipe should move just 1 app"; on where it lands: "when I'm swiping fast, usually I'm trying to find a window to land on, so maybe left aligned is fine and centering only for slow drag". Centring a half-width column leaves a quarter showing each side instead of another half. | A flick projected by its speed across several columns (upstream behaviour); landing a flick centred (Claude's suggestion). |
| 2026-12-04 | **A slow drag follows the fingers until release and settles on the nearest resting place of any column: flush left, centred, or flush right.** A long drag can cross any number of columns. | Owner: "long swipe will just allow until they release it. So for slow swipe, user can aim to center a screen if its 66%, 50%, etc, or long swipe to go beyond 200% for many pages too". | Only flush-left and flush-right resting places (upstream behaviour). |
| 2026-12-04 | **The drag keeps its present speed relative to the fingers.** | Owner: "whatever slow drag we have now is fine to keep". | Making the strip move exactly as far as the fingers (Claude's suggestion). |
| 2026-12-04 | **Switching to an app, or picking a window in Overview, centres that window's column** when it is narrower than the screen. **Clicking a window does not**: the strip moves only as far as needed to show it. | Owner, asked about each: switching apps or picking in Overview "yes"; clicking "no". | Centring on every focus change; never centring on focus. |
| 2026-12-04 | **The first and last columns may rest centred,** with desktop showing beside them; dragging further rubber-bands back. *(default)* | Needed for a centred resting place to exist for the end columns. | Clamping the strip so its ends never leave the screen edges. |
| 2026-12-04 | **How many columns a flick moves is not a setting.** | Owner, on making it customisable: "ok ignore for now". | A setting for columns per flick. |
| 2026-12-04 | **Accepted by the owner: a fast flick moves one column and lands it against the left edge; a slow drag follows the fingers and settles on the nearest resting place.** The switch between the MacBook screen and the TV is left for a later session. | Owner: "works well"; on the screen switch, "lets wait for next time". | n/a |

</details>

## Menu-bar menu

**Where it stands:** The menu shows the app name, the kind of screen in use, that screen's width toggles, opening width and rows, then Re-tile all, Pause tiling, Settings and Quit.

**Replaced:** none

<details>
<summary>5 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **The menu holds the width options for the screen in use; everything explanatory goes.** No version number, controls grid, help card, App Rules, Advanced or Help entries. | Owner, on upstream's menu: "We need fix tooltip/instructions in the menubar too, and maybe put the columns options here", then approved the mock-up: "Yes, build it". The settings window keeps the same options for all three kinds of screen. | Keeping the controls grid with rewritten help text; options only in the settings window. |
| 2026-12-03 | **Focus-follows-mouse and move-mouse-to-focused-window are removed as features.** | They were only reachable from the menu tiles being removed, and the owner focuses by click, scroll or Overview. Approved with the menu. | Keeping the tiles. |
| 2026-12-03 | **Pause tiling uses the tiler's own off switch:** windows stay where they are, shortcuts and gestures stop, and resuming re-tiles. Not remembered across launches. *(default)* | It already existed and is what quitting uses. | Pausing shortcuts only. |
| 2026-12-04 | **The menu gains a rows control and a "Re-tile all" action** that rearranges every tiled window to the current screen's settings: one column per window at the opening width, stacked to the chosen rows, in the current order. | Owner: on first use of a screen "maybe some stuff are not remembered yet. Maybe we need to have a button to Re-organise now... I click Re-tile all now, and all the screens will be in halves". | Relying only on the automatic first-use arrangement. |
| 2026-12-04 | **Selected toggles use the accent colour, as in the settings window, and the opening-width choices reflow smoothly when a toggle changes.** | Owner: "Unable to see active state clearly. Should look like the settings with blue for active" and "The percentages glitches around when toggling... redo that logic or rendering so its not like hardcoded and just reflows naturally". | The first build's faint selected state and fixed-size segments. |

</details>

## Release and working agreements

**Where it stands:** The fork is named ZmniWM, has its own identity, and the updater is removed first.

**Replaced:** none

<details>
<summary>8 decisions</summary>

| Date | Decision | Why | Turned down |
| --- | --- | --- | --- |
| 2026-12-03 | **The fork is named ZmniWM.** | Owner's choice. | None discussed. |
| 2026-12-03 | **Only the app's name, bundle id and storage folders change; internal module and type names stay OmniWM.** *(default)* | Renaming the module would touch about 2,000 files for nothing the user can see. Settings live in their own folder so the installed upstream app is untouched, and the two refuse to run together. | Renaming every target and type. |
| 2026-12-03 | **Never run the whole test suite on the owner's Mac; build, then run quiet pure-logic suites by name.** | Owner: "are the test useful? It takes quite long and is very distracting on my computer". The suite took over 30 minutes and opened windows on screen. | A full run after every stage. |
| 2026-12-03 | **Builds run at lowest priority on 4 cores, one at a time.** | The owner killed Xcode because compiling on all cores lagged the machine. | Unthrottled builds. |
| 2026-12-03 | **Build on Xcode's released Swift, not upstream's nightly snapshot.** *(default)* | The snapshot is not installed; a released compiler fits the stability goal. Cost six small source tweaks. | Installing the snapshot toolchain. |
| 2026-12-03 | **Remove the updater first and give the fork its own name and bundle id.** *(default)* | The updater installs upstream releases, which would overwrite the fork. A separate identity lets it sit beside the installed OmniWM. | Leaving the update check on. |
| 2026-12-04 | **Accepted by the owner in real use:** Overview (feel, pictures filling cards, typing to filter), the menu, new windows opening at the opening width, the desktop tile (place, click to select, edge resize, width kept in use and after restart), and no screen recording while Overview is closed. Not yet tried: switching between the MacBook screen and the TV. Still wrong: no resize cursor on the tile's edges. | Owner's replies item by item: "works", "others work", "yes", "will try later", "no resize cursor but still resizable". | n/a |
| 2026-12-04 | **Accepted by the owner: dragging the desktop tile's edge now resizes it in place**, after the fix that stops the strip moving during an edge drag. The resize cursor on the edges was confirmed earlier the same day. | Owner: "Works now". | n/a |

</details>

## Open questions

- **Portrait screens.** Should a screen turned to portrait keep its vertical strip (it does today via `Monitor.autoOrientation`) or be pinned horizontal?
- **Control+Command+F.** It is the system's own fullscreen toggle; the plan reuses it for the tiler's fullscreen. Acceptable? (Q, Space and D are avoided.)
- **Fixed shortcut keys.** Is "only the modifier can change" right, or should each key be rebindable?
- **The five settings.** Is anything missing that you would change more than once, such as gap size?
- **Desktop tile details.** Dialogs stay with their window; the tile disappears when empty; a new floating window opens the tile next to the focused column. Right?
- **Drag snapping per screen.** A drag now snaps to the widths ticked for that screen, not to six fixed fractions. Confirm.
- **Defaults.** Halves and thirds on every screen; opening at 100 on Laptop, 50 on Desktop, 33 on Large. Right?
- **Rows.** Fixed at 2 on Large only. Should rows be a setting too?
- **Two active screens.** Is tiling only the main one acceptable?
- **Hiding menu-bar icons and window borders.** Both are planned for removal; borders are already off in the owner's settings. Confirm.
- **Move rules.** Are the Shift+arrow rules what you expect?
- **Overview without the two-way trial.** Acceptable to build the stable design only and judge it on logged frame times?
