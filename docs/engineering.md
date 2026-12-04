# Engineering notes

How today's build is put together, and the order of work for the strip-down. When this file and `docs/spec.md` disagree, the spec wins.

Paths are relative to `Sources/OmniWM/` unless they start at the repo root. Line counts are from 2026-12-03.

## Targets and identifiers

- Swift package, tools 6.5, macOS 26, Apple Silicon. Bundle id today `com.barut.OmniWM` (upstream's). The fork is ZmniWM and needs its own bundle id.
- Source: about 334k lines of Swift and 88k of vendored C++. Tests: about 405k lines in `Tests/OmniWMTests` (flat, 1,314 Swift files).
- Upstream's architecture guide is `website/src/content/docs/developers/architecture.md` (1,272 lines). Move it into `docs/` before `website/` is deleted.

## Core pipeline (keep)

Four stages, all on the main actor:

1. **Intake** (`Core/Intake`): one event buffer drained once per run loop.
2. **World** (`Core/World`, `Core/Reconcile`): `WorldStore.commit` is the single writer. A pure reducer produces an action plan; invariants are checked on every commit.
3. **Effector** (`Core/Controller/LayoutRefresh*`, `Core/Ax`): writes window frames through Accessibility.
4. **Surface** (`Core/Surface`): tab rails, placeholders, masks.

Layout engines may only be mutated inside a sanctioned `WorldStore` scope (`workspaceManager.withEngineMutationScope`). Any new hook on screen change must go through it.

## Key files for the new behaviour

| Behaviour | Where |
| --- | --- |
| Column width model (`.proportion` / `.fixed`) | `Core/Layout/Niri/NiriSizingTypes.swift`, `NiriContainer.swift` |
| Preset list (one engine-wide list today) | `NiriLayoutEngine.swift` `presetContainerPrimarySpans`; read in `NiriLayoutEngine+Sizing.swift` and `+CentreCycle.swift` |
| Per-screen settings resolve | `Core/Config/MonitorNiriSettings.swift`, `NiriSettings.resolved(for:)`, `Core/Controller/NiriLayoutHandler+Configuration.swift` |
| Drag resize (all three paths end here) | `NiriLayoutEngine+ResizeUpdate.swift` `resizeColumnPrimarySpan`, `applyPrimarySpanResize` |
| New window placement | `NiriLayoutEngine+Windows.swift` `addWindow` |
| Screen connect / disconnect | `Core/Monitor/DisplayConfigurationObserver.swift`, `Core/Controller/MonitorConfigurationHandler.swift`, `NiriLayoutEngine+Monitors.swift` |
| Layout snapshot and restore to a subset of windows | `Core/Layout/Niri/NiriLayoutHistory.swift` `restoreLayoutSnapshot` |

Notes:

- A screen is identified at run time by `CGDirectDisplayID`, which can change on re-plug. Key per-screen memory by display UUID.
- A window is identified by pid + window id (`WindowToken`). Stable while the app runs, lost when the app relaunches. This is why per-screen memory is in-memory only for now.
- A profile is a set of divisions (2, 3, 4), an opening width and rows. Widths are the union of k / n for each ticked n, and replace the stored preset list. Drag snapping reads the same list. Opening width maps onto the existing per-screen `defaultContainerPrimarySpan`.
- There is no built-in-display check in the code today. Screen profiles need one (`CGDisplayIsBuiltin`) plus the working-area width.
- There is no limit on windows per column today. Automatic rows adds one in `addWindow`.
- Sizing code branches on strip orientation (horizontal / vertical) throughout. Vertical strips are to be removed; until then every sizing change must handle both.
- Switching the preset list must reset each column's remembered preset index, since it points into the old list.

## Overview

Built on 2026-12-03 as a panel above the windows with one layer per window (`Core/Overview`).

- **Pictures on open:** one ScreenCaptureKit screenshot of the whole display at native pixels, requested synchronously on the gesture's first event (or the shortcut), with this app filtered out so no Overview, tab-rail or edge-picture panel can be in it, and window shadows off (`OverviewDisplayCapture.swift`). Every window fully on screen and overlapped by no other on-screen window shows its rectangle of that one IOSurface through `contentsRect`; nothing is copied (`OverviewDisplayCrop.swift`, pure and tested). Their older pictures are dropped first, so until it lands (tens of ms) the card is see-through and the window itself shows. Overlapped, partly off-screen and native-fullscreen windows get a full-size per-window still (`OverviewStillCapture.swift`); parked windows keep their cached picture, or get a drawn-size still if they have none. No crop is used while the strip is moving. If the screenshot fails, the cropped windows fall back to per-window stills.
- **Streams:** live streams at drawn size times backing scale in 64 px steps (`OverviewCapturePolicy.swift`). None starts while the zoom runs; once it settles they start four at a time, the selected window first, then hot ones, then larger cards. On the zoom back, the streams of windows that land on screen grow in place to their landing size, the others stop, and only a landing window with neither a running stream nor a full-size picture gets a still. The hovered or dragged window and the zoom back run at the display's refresh rate; the rest at 20 per second. Memory budget: 8 screens of pixels, between 256 MB and 1 GB; the display picture is one screen, counted once however many cards share it.
- **Capture list:** the ScreenCaptureKit window, display and app list is refreshed half a second after windows appear, off the main thread, so opening never waits on a query. The wallpaper picture is kept between sessions and retaken two seconds after a close.
- **Drag preview:** `NiriLayoutEngine.withHypothesis` applies the would-be drop to the real engine, reads the solved layout, and puts every node back (`NiriLayoutEngine+Hypothesis.swift`, `NiriLayoutEngine+OverviewDrop.swift`). The same `performOverviewDrop` commits the drop. A test compares about 50 properties per node before and after.
- **Measurement:** every close logs one line through `Log.overview`: `overview windows=10 display=3456x2234@120 frames=82 p50=8.3ms p95=8.4ms max=12.5ms over=1 budget=8.3ms open_p95=8.4ms open_max=9.1ms close_p95=8.4ms close_max=12.5ms stalls=0 stall_ms=0ms first_sharp=38ms crops=3 stills=61ms streams_during=0 streams_after=10 solves=0 solve_p50=- solve_max=-`. Frame gaps come from a display link during the open and close transitions only; `stalls` counts gaps over twice the budget and `stall_ms` sums them; `first_sharp` is from the gesture's first event to the first full-resolution picture of an on-screen window; `crops` is how many windows were cut from the display picture; `stills` is the first per-window still batch; `streams_during`/`streams_after` count stream starts during and after a transition. Read it with `/usr/bin/log show --last 2h --predicate 'subsystem == "com.zacheryng.ZmniWM" AND category == "overview"'`. Use the full path: in zsh, bare `log` is a shell builtin and prints nothing useful.
- **First real readings (2026-12-04, MacBook display at 120 Hz, 10 windows):** median frame 8.3 ms (on budget), p95 16.7 ms, worst 39 to 75 ms, and stills arriving after about 300 ms. So the opening zoom started from stale pictures and hitched. The display picture, deferred stream starts, close-time stream growth and the kept wallpaper are the fix; not yet measured on the owner's machine.
- Shrinking the real windows through SkyLight transforms was not built; upstream found it unstable (`docs/spikes/spatial-camera-overview.md`).

## The desktop tile

- Today floating windows are outside the column tree: a `WindowState` with mode `.floating` and a free frame, ordered among the tiled windows.
- Planned: one special column in the strip with no tiled windows. Each floating window's frame is stored relative to that column's rectangle, clamped inside it, and translated with it when the strip scrolls.
- Because no tiled window occupies that rectangle, ordering problems disappear without changing window levels.
- The tile and the relative frames are part of the per-screen arrangement.
- `Core/Rules` already separates dialogs and sheets from user-floated windows; only the latter go in the tile.

## Interface planned

One way of meeting the spec. `Mod` is the chosen modifier combination, default Control+Command.

| Keys | Action |
| --- | --- |
| Mod + Shift + ← / → | Move the column left / right |
| Mod + Shift + ↑ / ↓ | Move the window up / down, into or out of a column |
| Mod + = / − | Next wider / narrower preset |
| Mod + Return | Full width on / off |
| Mod + F | Fullscreen on / off |
| Mod + T | Tabs on / off for the column |
| Mod + G | Float / tile the window |
| Mod + O | Overview |
| Mod + Z / Shift + Z | Undo / redo layout change |

There are no focus shortcuts; plain Mod + arrow is left unbound so apps keep it. Keys are fixed. Avoid Q, Space and D on Control+Command: macOS uses them for lock screen, the emoji picker and word lookup. Mod + F replaces the system fullscreen toggle on purpose.

Gestures: three-finger sideways swipe scrolls the strip; three-finger swipe up opens Overview, swipe down closes it.

Settings: one window, one page, five rows (start at login, shortcut modifier, halves / thirds / quarters checkboxes with icons for Laptop / External / Large, opening width for each, apps that float). Fixed values: gap 6, animations on.

## Where the new pieces live

| Piece | Files |
| --- | --- |
| Screen profiles and widths | `Core/Layout/ScreenProfile.swift`, `Core/Config/ScreenSettings.swift`, `NiriLayoutEngine+ResizeSettle.swift`, `NiriLayoutEngine+ProfileSnap.swift` |
| Per-screen memory | `Core/Layout/ScreenArrangementMemory.swift`, `NiriLayoutEngine+ScreenArrangement.swift`, `Controller/NiriLayoutHandler+ScreenArrangement.swift`; saved and restored inside `MonitorConfigurationHandler.handle` |
| Desktop tile | `Core/Layout/DesktopTileGeometry.swift`, `NiriLayoutEngine+DesktopTile.swift`, `Core/Rules/DesktopTileAdmission.swift`, `Controller/WMController+DesktopTile.swift`. The tile is a column (`NiriContainer.isDesktopTile`); members keep mode `.floating` and store `tileFrame` as shares of the tile |
| Settings | `Core/Config/SettingsFile.swift`, `SettingsStore.swift`, `ShortcutModifier.swift`; fixed values in `Core/Config/FixedSettings.swift`. File: `settings.json` in the config folder |
| Shortcuts | `Core/Input/ShortcutTable.swift` (the 13, used by registration and the settings list), `Core/Input/Hotkeys.swift`, `NiriLayoutEngine+ShortcutMoves.swift` |
| Menu and settings window | `UI/StatusBarController.swift`, `UI/SettingsWindowController.swift`, `UI/ScreenOptionsViews.swift` |
| Re-tile all | `ScreenArrangement.retiled` in `Core/Layout/ScreenArrangementMemory.swift`, `NiriLayoutHandler.retileAll`. One undo step; replaces the screen's saved arrangement |
| Option chips | `OptionChip`, `OpeningWidthChips`, `RowsChips` in `UI/ScreenOptionsViews.swift`. Selected chips draw their own accent fill because a menu's window is never key, so system controls look inactive there |

## What the app leans on in macOS

Audited on 2026-12-03. Public APIs are used wherever one exists; the private ones below have no public equivalent for what they do.

| Area | API | Why |
| --- | --- | --- |
| Moving and sizing other apps' windows | Accessibility (public), plus private `_AXUIElementGetWindow` | The only way to place another app's window; the private call maps an element to its window id |
| Window and Space events, queries | SkyLight (`SLS*`) connection, notifications, window queries, Space queries | No public source of system-wide window created/destroyed and Space events |
| Ordering the app's own overlay panels | SkyLight transactions; private `NSWMWindowCoordinator` with `NSWindow.order` as fallback | Flicker-free ordering of tab rails and edge pictures |
| Focus without raising the app | `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo` | No public way to focus one window of an app |
| Three-finger gestures | `MultitouchSupport.framework`, loaded at run time | Raw multi-finger touches are not public; pinch uses public `NSEvent` |
| Overview pictures | ScreenCaptureKit (public) for the opening display picture, stills and live streams; `SLSHWCaptureWindowList` for the wallpaper and edge pictures | |
| Shortcuts | Carbon `RegisterEventHotKey` (public) | |
| Start at login | `SMAppService` (public) | |

Dead private code still present: the SkyLight window-surface functions and the layer-context and rim exports in `OmniWMLayerCorners` served the removed window borders and have no caller.

Motion:

- **The strip** (scroll, width changes, reorder, screen switch) is driven by one `CADisplayLink` per display. Each tick advances spring and deceleration animations in `Core/Animation` and writes window frames through Accessibility. Writes go to a per-app, latest-wins mailbox, so a slow app drops intermediate frames instead of queueing them. There is no fixed rate cap: the limit is each app's Accessibility round trip. This is inherent to tiling other apps' windows; there is no public or stable way to transform them on the render server. Edge-picture panels cover windows that are parked or at the screen edge.
- **Overview** runs on Core Animation: `CASpringAnimation` and `CABasicAnimation` on layers, with a display link only while fingers are tracked. No window frames are written until a drop commits or Overview closes.
- **Reduce Motion** is honoured through `MotionPolicy`.

Custom-drawn where a native control would be possible: the Overview search field, tab control and close button (text and shape layers), the fullscreen placeholder button, and the tab rail. The menu, settings, permissions window and alerts are native.

## Strip-down: done

Finished on 2026-12-03 in six commits (`0ee2a960` to `b73bd215`). Source went from about 334k to about 150k lines of Swift; there are no package dependencies. After the settings rebuild the targets are `OmniWM` (the app library), `OmniWMApp`, `OmniWMLayerCorners` and the tests; source is about 123k lines.

Left in place because it is woven through live code (a cleanup pass on 2026-12-03 removed everything provably unreachable):

- Vertical strip orientation: about 60 files branch on it through the sizing maths. Orientation is fixed horizontal.
- Engine options behind fixed values in `FixedSettings.swift`: shrink-to-fit, edge peek, overscroll, centring modes, infinite loop, single-window fit.
- The `.focusFollowsMouse` focus origin and its policy checks; nothing produces it any more.
- App-rule title, regex and app-name matchers; only the floating list and built-in minimum sizes use the rule engine.
- Multi-workspace plumbing called from the display-change path: `MonitorTopologyRestorePlanner`, `MonitorRestoreAssignments`, the disconnected-workspace cache, workspace garbage collection.
- Overview's generic preview builder and per-workspace section model.
- Steam updater window handling (live behaviour for Steam users).

Known behaviour from the strip: with two active displays every window is tiled onto the main one. The settings window is a plain window and does not tile.

## Build, test, release

Toolchain: Xcode's released Swift (6.4 at the time of the fork), not a snapshot. Warnings are errors.

Builds are throttled so the owner's Mac stays usable. Never run two at once.

```bash
nice -n 19 swift build --arch arm64 -j 4
```

```bash
nice -n 19 swift build --build-tests --arch arm64 -j 4
```

Tests: never run the whole suite (over 30 minutes, and some suites open windows on screen). Run pure-logic suites by name:

```bash
nice -n 19 swift test --arch arm64 -j 4 --filter NiriLayoutHistoryTests
```

Install and launch the dev copy as `~/Applications/ZmniWM Dev.app`. Sign with the owner's Apple Development certificate so macOS keeps the Accessibility grant across rebuilds. Quit the upstream OmniWM first; the two refuse to run together. Ask the owner before launching.

```bash
OMNIWM_SIGNING_IDENTITY="Apple Development: Zachery Ng (873NX9656J)" nice -n 19 ./Scripts/omniwm-dev.sh install
```

Dev settings live in `~/.config/zmniwm-dev`, release settings in `~/.config/zmniwm`. There is no formatter or linter step; the Makefile has only build, install and localization targets.

## Code-level issues

- `docs/architecture-upstream.md` is upstream's architecture guide, kept as reference. It describes removed subsystems too.
- Test coverage was cut hard during the strip. Ten pure-logic suites (142 tests) were written afterwards for kept behaviour: gestures, wheel scrolling, rules, focus scrolling, geometry, fullscreen, tabs, screen switches and undo. Still uncovered because they need a live controller: native fullscreen, the gesture state machine, parked-edge clicks and app-activation handling.
