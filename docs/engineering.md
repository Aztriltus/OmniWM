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

## Interface today

- 250 shortcut commands in `Core/Input/ActionCatalog*.swift`; 94 have default keys. Categories: workspace 53, focus 64, move 12, monitor 11, layout 57, column 29, palette 19, overview 5.
- 221 settings in 19 pages (`UI/SettingsSection.swift`, `UI/SettingsDetailView.swift`).
- Settings file: `~/.config/omniwm/settings.luau`, a typed Luau table, hot-reloaded. An older `settings.toml` is converted once at launch and then ignored.
- Runtime state: `~/.local/state/omniwm/runtime-state.json`.

## Strip-down order

Each stage ends with a building app and a green test run. Tests for a deleted feature are deleted with it.

1. **Fork hygiene.** New name and bundle id. Remove the updater (`App/UpdateCoordinator`, `GitHubReleaseService`, `AppSelfUpdater`). Baseline `swift test`.
2. **New behaviour on the existing code.** Share-based drag resize with snapping; per-screen presets; screen profiles; automatic rows; per-screen arrangement memory; the desktop tile; the Overview trial and rebuild.
3. **Standalone extras** (clean deletes): `QuakeTerminal/` with the GhosttyKit binary target and its linker flags; `Core/WindowSwitcher`; `Core/AppTheming`; `Core/Clipboard`; `Core/Sleep`; `IPC/` and the `OmniWMCtl` target; the `ScriptARC*.swift` audit files; Sponsors, Welcome, LaunchOverlay; repo-root `styles/` and `website/`.
4. **Shell bundle** (remove together): `Core/Shell`, `ShellDefault/`, `ShellApps/`, targets `OmniWMShellCore`, `OmniWMMaterialColor`, `OmniWMWiFiSPI`, `OmniWMAudioTap`, `OmniWMNowPlaying`, `OmniWMMetadata`, `ShellRender.cpp`, `UI/Shell*`. This takes `UI/CommandPalette`, `Core/Launcher`, `OmniWMLauncherSPI`, `UI/HiddenBar`, `UI/MenuAnywhere` and `Core/Menu` with it. `UI/WorkspaceBar` hosts the shell runtime and goes here too.
5. **Workspace and multi-screen surfaces** (including Overview's workspace sections and "new workspace" drop target). `Input/WorkspaceAction.swift`, `ActionCatalog+Workspace.swift`, `ActionCatalog+Monitor.swift`, `Controller/WorkspaceSwipePresentation*`, `UI/WorkspacesSettingsTab.swift`, monitor setup UI, mouse warp, cross-display drags. Default settings become one workspace on the main display. `WorkspaceDescriptor` stays.
6. **Other entangled features.** Scratchpads (108 files reference them), window marks, keyboard modes and hyper key, media keys, `Core/Border`, config scripting (`Core/Config/ConfigScript*`), vertical strips, edge pictures.
7. **Dwindle layout.** `Core/Layout/Dwindle`, `Controller/DwindleLayout*`, and the Dwindle cases in Reconcile, WorldStore, Config and Overview. 122 files outside its folder reference it.
8. **New settings page and shortcut list.** Then move settings to a plain file and remove `OmniWMLuau` and `OmniWMScriptHost` if the owner agrees.

Things that stay although they look optional: `Core/Diagnostics` logging hooks (woven through 41 files; only the capture UI goes), `Core/Rules` (decides tile or float when a window appears), `Core/Multitouch` (trackpad scrolling), `Core/Spaces` and `Core/SkyLight` (native fullscreen and window ordering), `Core/LockScreen`, and the model targets `OmniWMAutomation` and `OmniWMIPC` until their imports are untangled.

`Core/Controller/WMController.swift` owns a lazy instance of nearly every feature controller, so every removal touches it.

## Build, test, release

Full build:

```bash
make build
```

Install and launch the dev copy (`~/Applications/OmniWM Dev.app`):

```bash
make dev-install
```

Full test suite, serial (required for runtime changes):

```bash
swift test
```

Sharded suite, for concurrency changes:

```bash
make test-shards
```

Format check, lint, localization and build:

```bash
make verify
```

`make setup` builds GhosttyKit through nix and is needed until stage 3 removes the terminal. There is no `make test` target.

## Code-level issues

- `docs/ARCHITECTURE.md`, `docs/CONTRIBUTING.md` and `docs/IPC-CLI.md` are upstream redirect stubs pointing at the website.
- `README.md` describes upstream OmniWM (845 of its 970 lines are sponsor avatars) and none of this fork.
- The installed app on the owner's Mac reads `settings.toml` (schema 5), so it predates the switch to `settings.luau`. The first launch of a build from this repo converts that file once.
