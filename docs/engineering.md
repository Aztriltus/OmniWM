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

Built on 2026-12-03 as a panel above the windows with one layer per window (`Core/Overview`). Refitted on 2026-12-04: nothing scrolls.

- **Fit rule** (`OverviewFitLayout.swift`, pure and tested): every column keeps its real width and height, all shrunk by one scale, laid out in strip order on one or more lines like wrapped text. For each line count the columns are split so the tightest line allows the largest scale (dynamic programming); the line count with the largest scale wins, the fewer lines on a tie within 1%, and the scale is capped at 0.6. Gaps 24 pt between cards and 40 pt between lines (room for a title); area is the screen less 48 pt sides, 56 pt bottom, 80 pt plus the notch at the top. Lines are centred across, the block centred down. Rows sit inside their column's card block as on screen; a fullscreen tile fills its card. `OverviewLayoutGeometry+NiriProjection.swift` builds the layout from it, and the drag preview (`OverviewViewportProjection.outcomeLayout`) runs the solved strip through the same rule, so cards part and lines re-wrap exactly as the drop will land. An empty desktop tile is still a column.
- **Removed with panning:** strip pan, its momentum and rubber band (`OverviewStripRubberBand`), overflow pills, the strip masks, right-drag and scroll-wheel input (`OverviewScrollInput`), drag auto-scroll, the Option+Shift scroll zoom, and committing pans on close (`NiriLayoutHandler+OverviewViewport`). The vertical `scrollOffset` maths is still in the calculator but has nothing to scroll. Pinch to focus a card stays.
- **Cards** (`OverviewCardEmphasis.swift`, `OverviewWindowLayer.swift`): at rest the picture is at 60% over a dark translucent card, with the app icon centred at 35% of the shorter side (32 to 128 pt, never over 80% of the card) with a soft shadow. The hovered, selected or dragged card shows the picture at full strength, the icon shrinks to 60% and fades, and the title appears on one line under the card; a 0.22 s spring between the two. During the zoom both fade in with progress, so the card starts identical to the window. Tabbed columns show their tabs as small app icons along the top of the card (`OverviewTabStrip`); clicking one shows that tab. Only the desktop tile is drawn as a region: faint fill, 1 pt outline.
- **Drop targets** (rebuilt 2026-12-04 after the owner reported drags between two windows cycling between the right place, stacking and no change; cause: targets were judged against the layout as it was when the drag began while the cards on screen moved to the previewed outcome, so aiming at the visible gap landed in another zone).
  - *Placements* (`OverviewDropResolution.swift`, pure and tested): a target is named against the strip without the dragged item (`OverviewDropPlacement`: `.column(i)` a new column before column i, `.row(column:row:)` a new row counted from the top, `.tab(column:)`, `.desktopTile`). That strip is the same whatever outcome is previewed, so "after column 2", "the gap", and "before column 3" are one value, and "below a" equals "above b".
  - *Resolved against what is on screen*: `OverviewLayout.dropScene(for:dragging:)` reads the scene from the arrangement drawn now (the previewed outcome at the cards' target frames, not their in-flight frames), without the dragged item, with where it is drawn (`shown`) and its frame (`slot`). Over a column: left half a new column before it, right half after it. Stacking only in the top or bottom 22% of a window card and the middle 60% of its width (`stackBandShare`, `stackWidthShare`); a tabbed column's top band takes it as a tab. Gaps, line starts and ends a new column there; below the last line the end; the desktop tile floats it at the pointer. Back at its own place is no drop (moving inside the tile always places it again). The dragged desktop tile reads every column by halves.
  - *Decision* (`OverviewDropTracker.swift`, pure state machine, tested with scripted pointer paths): (1) sticky slot: while the pointer is inside the slot grown by 12 pt or 20% of its shorter side, whichever is larger, the target holds; (2) movement gate: after a change nothing changes until the pointer has moved 10 pt from where it was; (3) dwell: a new target is adopted after 90 ms in its zone, restarting when the zone changes, so a sweep faster than about 2.5 pt/ms rearranges nothing until the pointer slows; release uses the target under the pointer if it has been there 40 ms, else the shown one. `OverviewDragSession` samples the pointer again when a dwell falls due, so a pointer that stops still adopts it. The old pre-drag zones and their 6 pt hysteresis are gone.
  - *Drawn*: the slot is an empty rounded rectangle at the frame the dragged window will take (accent colour, 8% fill, 45% 1 pt outline, card corner radius; `OverviewLayerRenderer+Columns.swift`, kept with the column layers so it slides with the reflow). The dragged card follows the pointer above everything at 92% of its slot (`draggedCardScale`), or at its landing size over the desktop tile, where no slot is drawn. The desktop tile's region moves to its place in the outcome too (`OverviewDragArrangement.tileRegion`).
  - The desktop tile itself can be picked up by its empty space and moves like a column through the same tracker (`tileMove`, `NiriOverviewDrop.moveDesktopTile`); `newColumnBeforeDesktopTile` names an empty tile.
- **Pictures on open** (rebuilt 2026-12-04, second performance pass). Three sources, tried in order, all cut per window through `contentsRect` from one picture of the whole display at native pixels with this app left out (`OverviewDisplayCrop.swift`):
  1. **The kept display picture** (`OverviewWarmDisplayCapture.swift`): one ScreenCaptureKit stream of the display Overview opens on, 4 frames a second at most and only when something changed, queue depth 3, this app excluded, running while tiling is on, Screen Recording is granted and Low Power Mode is off. Frames land on a private queue; only the newest is kept, so between sessions it costs the main thread nothing. It serves the open when it is the display's size and shows the windows where they are (`OverviewWarmFrameRule`, pure and tested): taken at least 50 ms after windows last moved (`OverviewGeometryClock`, bumped by the strip's display-link ticks, every Accessibility frame write, observed frame changes, windows appearing or going, display changes and Overview closing), or, failing that, the stream has run quietly for 350 ms (one frame interval at 4 fps plus 100 ms) since the last move and since it started. The second half was added on 2026-12-04: the stream delivers only when the screen changes, so the frame showing the windows' final places is composited within a frame or two of the last move (under 50 ms after it, and the observed-frame-change bump arrives after the move itself), and with nothing else changing on screen no later frame comes; Overview's own panel is left out of the stream, so the bump at every close made the picture unusable until something unrelated changed on screen. Under the old rule the kept picture could almost never serve right after the strip moved or Overview closed. Risk of the quiet rule: it trusts ScreenCaptureKit to deliver a frame within one interval of any change; a stream that silently stopped delivering would serve an old picture (it is dropped when the stream reports a stop). Why it did not serve is logged per session as `warm=` (below), and the stream logs `overview_warm start display=<id> size=<w>x<h>`, `overview_warm stop reason=<disabled|low_power|no_permission|no_display|display_changed>` and `overview_warm failed error=<…>` (each failure once until the stream starts again or fails differently). The crops go into the cards synchronously inside `beginOpening`, before the first frame is drawn. Cost: about 95 MB of surfaces resident on a 3472x2266 display, and a display copy up to four times a second while the screen changes, none while it is still. The menu-bar screen-recording indicator stays on while it runs (the edge pictures already stream between sessions).
  2. **The touch-down picture**: when three fingers touch down where a swipe up would open Overview and the kept picture cannot serve, the one-off display picture is requested then (`prepareOpeningPicture`), a recognition delay before the swipe commits. At most one per 0.6 s, none while the strip moves or in Low Power Mode; used only if no window moved since it was asked for.
  3. **The one-off display picture** (`OverviewDisplayCapture.swift`), requested in `beginOpening` as before. Skipped while the strip's display link runs (`strip_moving`): the opening swipe never starts it (an Overview swipe commits on its vertical direction and the strip's link runs only for column-scroll gestures and scroll animations), so this only fires when Overview is opened during a strip animation.
  The filter excludes this app by application, or, when ScreenCaptureKit did not list this app, by its known windows (`PreviewCaptureCoordinator.displayFilter`). Eligibility (`OverviewDisplayCrop.sources`, pure and tested): a drawn window fully on the display and overlapped by no other drawn window by more than 2 pt; hidden tabs are not drawn and neither block nor get cut; tiles 6 pt apart never overlap; windows parked at an edge show 0.5 pt and are off the display; this app's tab rails and edge pictures are not windows here. Overlapped, partly off-screen and native-fullscreen windows get a full-size still (`OverviewStillCapture.swift`); parked windows keep their cached picture or get a drawn-size still. If the picture fails, the cropped windows fall back to stills and the error is logged (`overviewDisplayPictureFailed error=...`).
- **Why the shared picture was never used before** (readings of 2026-12-04, build 350bae94, `crops=0` in every session): that build counted every window it knew for overlap, inactive tabs included, so every tabbed column's shown tab went to a still, and it could fail silently in three more ways the log could not tell apart (no capture target, strip moving, capture failed). Reading the code does not settle which one fired; `crop_skip` now says, and the kept picture removes the dependence on request timing.
- **Transform-only zoom** (`OverviewCardTransform.swift`, pure and tested; `OverviewWindowLayer.updateGeometry`). While the open or close runs, finger-tracked or springing, each card stays laid out at its resting slot and moves by `transform` (scale about the centre plus translation from the slot to the interpolated frame) and `opacity` only: no frame, bounds, corner radius, shadow path, sublayer layout, text or `contents` change per frame, and unchanged properties are not written. The picture, icon, title, tab icons and ring ride along; the corner radius and shadow scale with the card during the zoom and are exact at rest. The release and close springs animate `transform` on the render server from the transform on screen (`OverviewLayerMotion`), so the hand-over from the fingers does not jump and a main-thread hiccup after release cannot show. At rest (and for reflows after drops) cards are laid out at their frame with the identity transform, as before. Hit-testing undoes the transform.
- **Kept between sessions** (`OverviewWindowSession`, `OverviewLayerRenderer`): the Overview panel per monitor is hidden at close, not closed, and reused while its monitor's id, display and frame are unchanged. Cards that leave the layout go to a pool of up to 32 (`OverviewReusePool`, pure and tested) with their picture released, and new windows take cards from it. Three seconds after services start, the panels are built, 12 spare cards are made, and each panel is ordered in once fully transparent and click-through, then out (`prewarm`), so the first open builds no window or layer tree. App icons are drawn once per bundle id at 256 px (`OverviewAppIcon.swift`) instead of taking `NSRunningApplication.icon`'s smallest representation on every layout.
- **Edge pictures** stop their streams when Overview has finished opening, not as it starts, so that work stays out of the transition.
- **Streams** (`OverviewCapturePolicy.swift`): a resting card streams at 1 pixel per point at 10 per second (5 under memory pressure); the hovered, selected or dragged card at the display's backing scale and refresh rate. Sizes round up in 64 px steps. None starts while the zoom runs; once it settles they start four at a time, the selected window first. On the zoom back, streams of windows that land on screen grow to their landing size at full rate, the others stop. Memory budget: 8 screens of pixels, between 256 MB and 1 GB.
- **Capture list:** refreshed half a second after windows appear, off the main thread. The wallpaper picture is kept between sessions and retaken two seconds after a close.
- **Drag preview:** solved once per target change. `NiriLayoutEngine.withHypothesis` applies the would-be drop to the real engine, reads the solved layout, and puts every node back (`NiriLayoutEngine+Hypothesis.swift`, `NiriLayoutEngine+OverviewDrop.swift`). The same `performOverviewDrop` commits the drop. Tests compare about 50 properties per node before and after, and the fitted preview with the fitted committed strip.
- **Measurement:** every close logs one line through `Log.overview`:
  `overview windows=10 display=3456x2234@120 frames=82 p50=8.3ms p95=8.4ms max=12.5ms over=1 budget=8.3ms open_p95=8.4ms open_max=9.1ms close_p95=8.4ms close_max=12.5ms stalls=0 stall_ms=0ms first_sharp=38ms crops=3 crop_skip=- stills=61ms streams_during=0 streams_after=10 solves=0 solve_p50=- solve_max=- stall_top=- main_ms=14ms unattributed_ms=0ms late_p95=0.4ms late_max=1.1ms warm=used stall_samples=0`
  - `frames`, `p50`, `p95`, `max`, `over`, `budget`: gaps between display refreshes while the open or close transition runs (finger-tracked or animated); the frame clock asks for the display's full rate. `over` counts gaps above 1.25 budgets. The frame clock is a `CADisplayLink` from the screen Overview opens on (`NSScreen.displayLink`), with `preferredFrameRateRange` minimum = preferred = maximum = the screen's `maximumFramesPerSecond`, in the main run loop's common modes. Gaps are differences of the link's `timestamp`, not of the wall clock at callback time. Because the link's callbacks run on the main thread and a blocked main thread skips refreshes, a timestamp gap is the main thread missing callbacks, not a presentation gap: the release and close springs run on the render server and keep presenting through a main-thread stall; only the finger-tracked phase drops frames on screen.
  - `late_p95`, `late_max`: how late each callback ran behind its own `timestamp`. Late callbacks with one-refresh gaps mean the main thread is busy but keeping up.
  - `warm`: `used` when the kept display picture served the open, else `skip:<reason>`: `disabled` (not wanted: tiling or Overview off, Reduce Motion, services not started), `low_power`, `no_permission`, `wrong_display`, `off` (wanted but not running: starting, restarting, or not in ScreenCaptureKit's list), `strip_moving`, `no_frame_yet`, `size_mismatch`, `stale_geometry` (windows moved after the newest frame and the stream has not been quiet for 350 ms since).
  - `stall_samples`: main-thread stacks the stall watchdog took (below).
  - `open_p95`, `open_max`, `close_p95`, `close_max`: the same, split by direction.
  - `stalls`, `stall_ms`: gaps over two budgets, and their total length.
  - `first_sharp`: from `beginOpening` (the swipe's commit, or the shortcut) to the first full-resolution picture of an on-screen window. About 0 ms when the kept picture served; the capture latency (typically 30 to 100 ms) when the one-off picture did.
  - `crops`, `crop_skip`: windows cut from a display picture, and when none was, why: `animations_off`, `strip_moving`, `no_permission`, `no_capture_target` (display not yet in ScreenCaptureKit's list), `no_eligible_window`, `capture_failed`, `closed_early`.
  - `stills`: time for the opening batch of one-off stills. `streams_during` / `streams_after`: card streams started during and after the transition. `solves`, `solve_p50`, `solve_max`: drag-preview arrangement solves.
  - `stall_top`: the three main-thread sections with the most time inside stalled frames, as `label:ms` (`OverviewMainThreadProfiler.swift`). `main_ms`: total time of the outermost timed sections during the transitions. `unattributed_ms`: stall time beyond each stall's own frame budget that no section covers.
  Sections are timed with two clock reads into a 1,024-entry ring that never allocates, only while a session runs; each stall is attributed when it is detected. Labels: `snapshot` (window list, SkyLight frame and title reads), `layout_solve`, `panel_build`, `panel_show`, `activate`, `layer_update` (card tree reconcile), `frame_update` (one zoom frame), `animation_install`, `picture` (a picture into a card), `display_crop`, `capture_request`, `still_delivery`, `stream_frame`, `stream_reconcile`, `wallpaper`, `shareable_content`, `close_prepare`, `close_teardown`, `edge_pictures`, `surfaces` (tab rails, fins), `strip_tick` (the strip's display link), `ax_frame_write`, `ca_commit` (Core Animation's commit, timed by run-loop observers either side of it; it contains AppKit's display pass, so `frame_update` can sit inside it), `recorder`.
  What to do next by `stall_top`: `ca_commit` or a large `unattributed_ms` means the render-server commit or something outside the app (look at layer count, offscreen passes, shadows, the panel's backing); `frame_update` means per-frame card work is still too heavy; `strip_tick` / `ax_frame_write` / `surfaces` mean the strip is moving windows during Overview and must be paused for the transition; `snapshot` / `layout_solve` / `panel_build` / `layer_update` mean the first frame's setup should move earlier (touch-down) or be cached; `stream_reconcile` / `stream_frame` / `still_delivery` / `picture` mean capture work should be deferred past the transition; `edge_pictures`, `shareable_content`, `wallpaper` point at that subsystem.
  After the summary come up to four `overview_stall` lines, one per distinct stack (its innermost ten frames), most frequent first, each under about 900 characters:
  `overview_stall n=3 at=open ms_into=42 top=libsystem_kernel.dylib`mach_msg2_trap app=OverviewSnapshot.build() stack=libsystem_kernel.dylib`mach_msg2_trap < SkyLight`… < OmniWM`OverviewSnapshot.build() < …`
  `n` is how many samples had that stack, `at` and `ms_into` the direction and time into the transition of the first one, `top` the innermost frame outside the app, `app` the innermost frame in the app's own image, `stack` up to ten frames innermost first.
  New labels on 2026-12-04, for work that ran on the main thread during transitions outside every timed section: `session_setup` (input monitors, observers and picture planning in `beginOpening`), `activate` (activating the app and making the panel key, now timed), `event_intake` (the event intake's drain: mouse, CGS window-server and Accessibility notifications, app activation, hotkeys), `ax_delivery` (results of Accessibility threads, `scheduleOnMainRunLoop`), `gesture_frame` (multitouch frames reaching the main thread; the finger-tracked `frame_update` nests inside it), `scroll_tap` (the event tap's synchronous wait on the main thread for scroll events), `layout_refresh` (the strip's scheduled relayout, visibility and removal refreshes and their completion; full rescans are asynchronous and not covered), `permission_poll` (the once-a-second `AXIsProcessTrusted`), `overview_input` (Overview's key and pinch monitor, `mouseMoved` hover), `animation_complete` (Core Animation's completion of the zoom), and `edge_pictures` now also covers the edge-picture windows' occlusion handler, which runs when Overview's panels cover and uncover them. Still not covered: the close's teardown after `recorder.end()` (outside any transition, so it cannot stall one), full rescans, card-stream start tasks, and the `NSWorkspace` activation notifications that do not go through the event intake.
- **Stall watchdog** (`OverviewStallWatchdog.swift`, 2026-12-04). While an open or close transition runs, and only then, a background thread at user-interactive priority wakes every 2 ms and compares the frame clock's heartbeat (stamped by its callback on the main thread) with the clock. When the heartbeat is older than 1.5 frame budgets it samples the main thread's stack: once as the stall is seen, then every 8 ms while it lasts, at most 4 per stall and 16 per session (`OverviewStallSamplingPolicy`). A sample is `thread_suspend` on the main thread, `thread_get_state` (`ARM_THREAD_STATE64`), a frame-pointer walk (`OverviewFramePointerWalker`: up to 48 frames, every record checked to lie 8-byte aligned inside [the stack pointer, the main pthread's stack top) before it is read, each next record strictly higher, pointer-authentication bits stripped with the 47-bit user address mask; the link register is added when it differs from the first record's return address, since a leaf such as a kernel trap has no frame of its own), and `thread_resume` straight after. Between suspend and resume only Mach calls and raw reads into buffers allocated beforehand run: the main thread may hold the malloc, dyld, Objective-C or Swift runtime lock, so allocating, logging or locking there could deadlock the app. A dry walk over a synthetic stack at creation warms anything the walk needs. Symbolication (`dladdr`, `swift_demangle` through `dlsym`) happens after the resume on the watchdog thread; the lines are formatted at session end (`OverviewStallReport`). arm64 only (compiled out elsewhere), off outside an app bundle (tests), `OverviewStallWatchdog.isEnabled` is the kill switch, and any failing Mach call disables it for the rest of the process with one `overview_stall_watchdog disabled stage=… kr=…` line. Risks, plainly: suspending the main thread is what crash reporters and samplers do, but it is invasive: if a resume ever failed the app would freeze (it is called unconditionally right after the walk, and a failure disables the watchdog); each sample stops the main thread for tens of microseconds, at most 16 times a session and only while it is already stalled; frame-pointer walks miss frames of code built without frame pointers (rare on arm64 macOS); a function that has called and returned can show its own address twice (folded when the symbols match). A test captures the test runner's own blocked main thread to check the whole path.
  What each stack would tell us: `top` in `mach_msg2_trap` with `app` in a SkyLight, Accessibility (`AXUIElement…`) or ScreenCaptureKit call means a synchronous call to another process; move it off the main thread or before the transition. `top` in `CA::Transaction::commit` or `CA::Context::commit_transaction` means the commit itself is heavy (layer count, offscreen passes, shadows). `top` in `__CFRunLoopRun`/`mach_msg` with no app frame means the main thread was idle and the callback was late for reasons outside the app (the display link or the system). `top` in `malloc`/`os_unfair_lock`/`_dispatch_…wait` means contention with another thread. An `app` frame in event-intake, Accessibility or layout handlers means that subsystem should be paused or deferred during transitions. An `app` frame in Overview's own code names the work to move out of the frame.
  Read it with `/usr/bin/log show --last 2h --predicate 'subsystem == "com.zacheryng.ZmniWM" AND category == "overview"'`. Use the full path: in zsh, bare `log` is a shell builtin. Tests give the recorder their own sink and profiler: until 2026-12-04 a recorder test wrote its made-up session (`windows=2 display=0x0@120 frames=2 ... close_max=41.7ms stall_ms=42ms`) into the same log every time the suite ran, which is what the first readings after the display-picture change were.
- **First real readings (2026-12-04, MacBook display at 120 Hz, 10 windows):** median frame 8.3 ms, p95 16.7 ms, worst 39 to 75 ms, stills after about 300 ms. The p95 may partly be the measuring link ticking at 60 Hz; it now asks for 120. Not yet measured after the display picture or the refit.
- **Keyboard open waits for pictures:** `open()` waits up to `stillsWaitLimit` (120 ms) for the opening pictures before it zooms, so controller tests that open with `open()` await the zoom (`awaitZoomStart` in `OverviewBehaviorTests`); the swipe path does not wait.
- Shrinking the real windows through SkyLight transforms was not built; upstream found it unstable (`docs/spikes/spatial-camera-overview.md`).

## The desktop tile

- **A permanent column** (`NiriContainer.isDesktopTile`). `NiriLayoutEngine.ensureDesktopTile` makes it when a strip has none: the first column, at the screen's narrowest width. Every layout sync makes sure it exists (`reconcileDesktopTile`), so a fresh strip, an empty strip and a screen without a saved arrangement all have it. It is never removed after that: every place that dropped an emptied column skips it (`removeWindow`, `removeTileByIdx`, `closeIfEmptied`, `cleanupEmptyColumn`, the interactive-move, live-carry, gather and batch paths, `claimEmptyColumnIfWorkspaceEmpty`, `removeEmptyColumnsIfWorkspaceEmpty`). The projection keeps it with no window (`projectedColumns`), so the strip lays it out and can scroll to it; a lone tiled window beside it gets no single-window fit (`singleWindowLayoutContext` returns nil whenever a tile exists). `validateSelection` falls back to the first window, never the empty tile.
- **Membership** (`Core/Rules/DesktopTileAdmission.swift`): a managed floating window joins whatever made it float (Mod+G, the apps that float, built-in rules, every heuristic), unless it is attached: AX role or subrole `AXSheet`; a WindowServer `parentId` other than itself; or `AXModal` while another window of the same app is tiled or in the tile (`WMController.appHasWindowOnStrip`). Mod+G always joins. Unmanaged windows are untouched. Members keep mode `.floating` and store `tileFrame` as shares of the tile.
- **Arrival**: the layout snapshot carries each member's last floating frame (`desktopTileArrivalFrame`). A window that joins is placed once, at the next layout: where it is when its centre lies inside the tile (pulled in only as far as needed), otherwise centred with the cascade (`DesktopTileGeometry.arrived`). Admission no longer places members itself, so there is one move.
- **Fit**: members shrink to the tile down to their minimum; a wider minimum widens the tile to the narrowest width that fits, or full width (`fitDesktopTileWidth`). A window wider than the tile at its minimum starts at the tile's left edge; one taller starts at its top (AppKit y-up) and overhangs the bottom.
- **Arrangement memory and undo**: snapshots keep the empty tile; restoring maps the snapshot's tile onto the strip's tile whatever its id. `droppingClosedWindows` keeps it empty; first use of a screen keeps its place and keeps its width when the screen offers it, else the narrowest (`ScreenArrangement.tileSizing`). A screen whose arrangement holds no window (only the empty tile) is not forgotten. Re-tile all leaves it in place and never pairs across it.
- **Overview**: the tile is a selection (`OverviewSelection.desktopTile`), in strip order for Tab and reachable with the left and right arrows; it is outlined like any non-window selection. With it selected, the width keys step it (`NiriLayoutHandler.stepDesktopTileWidth`, one undo step), then the projection refreshes as after a tile drag. Hover only emphasises cards, as for windows. Drag to reorder is `moveDesktopTile`.
- **The frame on the real desktop** (`Core/Surface/DesktopTileFrame.swift`, geometry in `Core/Layout/DesktopTileFrameGeometry.swift`). One click-through `NSPanel` per display, made and removed by `DesktopTileFrameManager` from the surface scene (`DesiredSurfaceScene.desktopTileFrames`, derived in `NiriLayoutHandler+DesktopTileFrame.swift`), registered with `SurfaceCoordinator` as kind `desktopTileFrame` with a passthrough hit-test policy and excluded from capture. It sits at the desktop-icon window level plus one, so it is above the wallpaper and icons and below every app window; no window is ordered against it. It draws two 1 pt rounded lines and nothing else: white at 28% on the tile's rectangle and black at 20% just outside it, corner radius 10 pt (the Overview's window cards). Reduce Transparency raises them to 50% and 35%, Increase Contrast to 80% and 60% (`DesktopTileFrameStyle`). The panel is clipped to its display, the lines are drawn for the whole frame.
- **Following the strip:** every on-demand layout plan (animation ticks, interactive moves and resizes) carries `WorkspaceLayoutDiff.desktopTileFrame`, read from the tile's `renderedFrame` as that tick laid it out, and `SurfaceReconciler.applyAcceptedDesktopTileFrame` moves the panel in `publishAcceptedLayoutSurfaces`, the same call that moves tab rails. Other changes (overview, lock screen, pause, displays) arrive through the full reconcile. The frame is hidden by `DesktopTileFrameVisibility` when tiling is paused, a tiled window is in tiler fullscreen, Overview is open, the display shows another app's fullscreen Space or the lock screen, the tile is parked or off the display, or the display is not the strip's.
- **Clamp:** members stay inside `DesktopTileFrameGeometry.innerRect`, the tile's rectangle less the frame's border, on adoption after a drag, on arrival, on every layout (so after a tile resize or a screen change) and in Overview. A window dragged by the mouse may cross the line until it is released. The strip already leaves the gap around every column, so the frame sits on the tile's rectangle (`gapInset` is 0) and lines up with neighbouring windows' edges.
- Because no tiled window occupies the tile's rectangle, ordering problems disappear without changing window levels.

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
| Desktop tile | `Core/Layout/DesktopTileGeometry.swift`, `NiriLayoutEngine+DesktopTile.swift`, `Core/Rules/DesktopTileAdmission.swift`, `Controller/WMController+DesktopTile.swift`, `Controller/NiriLayoutHandler+OverviewStrip.swift` (width from Overview), `Overview/OverviewSelection.swift`. The tile is a permanent column (`NiriContainer.isDesktopTile`); members keep mode `.floating` and store `tileFrame` as shares of the tile |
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

- `OverviewStructuralMotionTests.testViewportEntrySlidesAnExistingCardWithoutStructuralArrivalFade` fails since the refit (73d839de): it expects a card outside the old strip ribbon to be culled, and ribbon culling went with panning. The test describes removed behaviour and should be deleted or rewritten.
- The controller suites `OverviewBehaviorTests`, `OverviewStructuralMotionTests` and `NiriSingleWindowRemovalTests` were repaired on 2026-12-04 (all failures were tests describing removed behaviour) and pass. They may flash a panel; ask the owner before running them.

- `docs/architecture-upstream.md` is upstream's architecture guide, kept as reference. It describes removed subsystems too.
- Test coverage was cut hard during the strip. Ten pure-logic suites (142 tests) were written afterwards for kept behaviour: gestures, wheel scrolling, rules, focus scrolling, geometry, fullscreen, tabs, screen switches and undo. Still uncovered because they need a live controller: native fullscreen, the gesture state machine, parked-edge clicks and app-activation handling.
