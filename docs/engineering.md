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

## Overview: today and the rebuild

Today (`Core/Overview`, 54 files, about 10.6k lines):

- A panel above all windows draws one layer per window. Each layer shows a ScreenCaptureKit stream of that window (`OverviewPreviewStream.swift`, `PreviewCaptureCoordinator.swift`).
- Each stream is requested at the thumbnail's own pixel size (`OverviewThumbnailSizing.swift`) with `scalesToFit`, at 5 frames a second (`minimumFrameInterval` 1/5). Anything drawn larger than the resting thumbnail, including the whole open and close zoom, is an upscaled small picture. This is the blur.
- A drag resolves to an insert position (`OverviewDropResolution.swift`: column insert, window insert before / after / swap) and draws a marker plus a ghost (`OverviewDragGhost.swift`).
- Gestures come from raw multitouch frames (`Core/Multitouch`, `Controller/MouseEventHandler+TrackpadRecognition.swift`).
- `docs/spikes/spatial-camera-overview.md` is upstream's design note. It rejected shrinking real windows through SkyLight transforms because clicks still land on the unscaled window and apps flicker when they redraw.

Rebuild direction. The owner agreed to choose by a measured trial:

1. **Sharp pictures.** On open, take one full-resolution still of every window (the SkyLight capture already used for the wallpaper, `Core/SkyLight/SkyLight+WallpaperCapture.swift`) so the zoom starts from real pixels. Then run live streams for visible windows at the size they are drawn times the backing scale, at the screen's refresh rate while a gesture is active.
2. **Outcome preview.** The layout engine is a pure function from a strip to window frames. During a drag, apply the would-be drop to a copy of the strip, solve it, and animate every thumbnail to its solved frame. Commit the same mutation on drop. No separate preview logic.
3. **Alternative to trial:** shrink the real windows with SkyLight transforms during the gesture only, with the panel taking all input. It would be the sharpest and closest to the window system, but upstream found it unstable; measure before deciding.

The trial should record frame time while zooming and dragging with 20 windows open on the 4K screen.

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

Settings: one window, one page, five rows (start at login, shortcut modifier, halves / thirds / quarters checkboxes with icons for Laptop / Desktop / Large, opening width for each, apps that float). Fixed values: gap 6, animations on.

## Where the new pieces live

| Piece | Files |
| --- | --- |
| Screen profiles and widths | `Core/Layout/ScreenProfile.swift`, `Core/Config/ScreenSettings.swift`, `NiriLayoutEngine+ResizeSettle.swift`, `NiriLayoutEngine+ProfileSnap.swift` |
| Per-screen memory | `Core/Layout/ScreenArrangementMemory.swift`, `NiriLayoutEngine+ScreenArrangement.swift`, `Controller/NiriLayoutHandler+ScreenArrangement.swift`; saved and restored inside `MonitorConfigurationHandler.handle` |
| Desktop tile | `Core/Layout/DesktopTileGeometry.swift`, `NiriLayoutEngine+DesktopTile.swift`, `Core/Rules/DesktopTileAdmission.swift`, `Controller/WMController+DesktopTile.swift`. The tile is a column (`NiriContainer.isDesktopTile`); members keep mode `.floating` and store `tileFrame` as shares of the tile |
| Settings | `Core/Config/SettingsFile.swift`, `SettingsStore.swift`, `ShortcutModifier.swift`; fixed values in `Core/Config/FixedSettings.swift`. File: `settings.json` in the config folder |
| Shortcuts | `Core/Input/ShortcutTable.swift` (the 13, used by registration and the settings list), `Core/Input/Hotkeys.swift`, `NiriLayoutEngine+ShortcutMoves.swift` |
| Menu and settings window | `UI/StatusBarController.swift`, `UI/SettingsWindowController.swift`, `UI/ScreenOptionsViews.swift` |

## Strip-down: done

Finished on 2026-12-03 in six commits (`0ee2a960` to `b73bd215`). Source went from about 334k to about 150k lines of Swift; there are no package dependencies. After the settings rebuild the targets are `OmniWM` (the app library), `OmniWMApp`, `OmniWMLayerCorners` and the tests; source is about 123k lines.

Left behind on purpose, to remove when convenient:

- `OmniWMIPC` / `OmniWMAutomation` still declare commands for removed features; core code imports their types widely.
- Multi-workspace plumbing that is unreachable but woven in: `MonitorTopologyRestorePlanner`, `MonitorRestoreAssignments`, the disconnected-workspace cache, catalog removal and garbage collection in `WorkspaceManager`.
- Steam updater window handling.
- Strings for removed features in the `.xcstrings` catalogs, and about 216 in-app strings that still say "OmniWM".
- Vertical strip orientation.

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

Dev settings live in `~/.config/zmniwm-dev`, release settings in `~/.config/zmniwm`. `swiftformat` and `swiftlint` are not installed, so `make verify` does not run here.

## Code-level issues

- `README.md` and `CONTRIBUTING.md` still describe upstream OmniWM.
- `docs/architecture-upstream.md` is upstream's architecture guide, kept as reference. It describes removed subsystems too.
- Test coverage was cut hard during the strip: whole test files were deleted when they stopped compiling, including some for kept features (trackpad gestures, app rules, gaps, floating placement, focus admission). Nothing replaces them yet.
