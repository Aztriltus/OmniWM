// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension NiriLayoutHandler {
    /// The tiled screen and its strip, read before a display change is applied.
    func screenDeparture() -> ScreenDeparture? {
        guard let controller,
              let engine = controller.niriEngine,
              let workspaceId = controller.activeWorkspace()?.id
        else { return nil }
        let monitor = controller.workspaceManager.monitor(for: workspaceId)
        return screenArrangements.depart(
            from: monitor.flatMap(ScreenIdentity.init(monitor:)),
            engine: engine,
            workspaceId: workspaceId,
            focused: focusedToken(in: workspaceId),
            displayId: monitor?.displayId
        )
    }

    /// Runs once the display change is applied and the engine knows the new screen and its profile. The strip is
    /// rearranged in place and the focused window kept selected and scrolled into view without animating; the
    /// relayout the display change already schedules then draws it once.
    func arriveOnScreen(after departure: ScreenDeparture) {
        guard let controller else { return }
        let workspaceId = departure.workspaceId
        let monitor = controller.workspaceManager.monitor(for: workspaceId)
        let screen = monitor.flatMap(ScreenIdentity.init(monitor:))
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, _, state, _, workingFrame, gaps, orientation in
            guard screenArrangements.arrive(departure, on: screen, displayId: monitor?.displayId, engine: engine) != nil
            else { return }
            let focused = departure.arrangement?.focused.flatMap { engine.findNode(for: $0, in: wsId) }
                ?? state.selectedNodeId.flatMap { engine.findNode(by: $0, in: wsId) as? NiriWindow }
                ?? engine.root(for: wsId)?.allWindows.first
            guard let focused else { return }
            state.selectedNodeId = focused.id
            engine.ensureSelectionVisible(
                node: focused,
                context: NiriInteractionContext(
                    workspaceId: wsId,
                    motion: .disabled,
                    workingFrame: workingFrame,
                    gaps: gaps,
                    orientation: orientation
                ),
                state: &state
            )
        }
    }
}

extension NiriLayoutHandler {
    /// Whether the strip holds a window outside the desktop tile for Re-tile all to arrange.
    var hasTiledWindows: Bool {
        guard let controller,
              let engine = controller.niriEngine,
              let workspaceId = controller.activeWorkspace()?.id,
              let root = engine.root(for: workspaceId)
        else { return false }
        return root.columns.contains { !$0.isDesktopTile && !$0.windowNodes.isEmpty }
    }

    /// A column move, a stack drop or a resize is in flight on the active strip.
    var isStripBeingDragged: Bool {
        guard let controller,
              let engine = controller.niriEngine,
              let workspaceId = controller.activeWorkspace()?.id
        else { return false }
        return engine.isLiveColumnMoveActive(in: workspaceId)
            || engine.isLiveStackDropPending(in: workspaceId)
            || isMouseResizeUnderway(engine: engine)
    }

    /// Re-tile all: the strip rearranged to the current screen's options in one animated undo step, the focused
    /// window kept and scrolled into view. The result is what this screen comes back to after a screen switch.
    func retileAll() {
        guard let controller,
              let engine = controller.niriEngine,
              let workspaceId = controller.activeWorkspace()?.id,
              !controller.isOverviewOpen(),
              !isStripBeingDragged
        else { return }
        let monitor = controller.workspaceManager.monitor(for: workspaceId)
        let screen = monitor.flatMap(ScreenIdentity.init(monitor:))
        let start = layoutChangeStart(in: workspaceId)
        let fit = monitor.map { monitor -> RetileFit in
            let frame = controller.niriWorkingFrame(for: monitor)
            let horizontal = resolvedOrientation(for: workspaceId, monitor: monitor, engine: engine) == .horizontal
            let minimums = (engine.root(for: workspaceId)?.allWindows ?? []).reduce(into: [WindowToken: CGFloat]()) {
                let minimum = $1.constraints.normalized().minSize
                $0[$1.token] = horizontal ? minimum.height : minimum.width
            }
            return RetileFit(
                minimums: minimums,
                space: horizontal ? frame.height : frame.width,
                gap: controller.innerGap(for: monitor)
            )
        }
        _ = applyLayoutHistoryStep(in: workspaceId, keepingFocus: true, frontsRestoredWindow: false) { engine, wsId, focused in
            // Timed like any other layout step, so the overflow undo can take the result back if a window refuses it.
            let timing = start.map {
                NiriLayoutStepTiming(
                    startedAt: $0.startedAt,
                    recordedAt: layoutStepClock(),
                    sizesAtStart: $0.sizes,
                    userActionCountAtStart: $0.userActionCount
                )
            }
            let step = screenArrangements.retile(
                on: screen, engine: engine, workspaceId: wsId, focused: focused, fit: fit, timing: timing
            )
            if step != nil { scheduleOverflowCheck() }
            return step
        }
    }
}
