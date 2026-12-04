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
        let screen = controller.workspaceManager.monitor(for: workspaceId).flatMap(ScreenIdentity.init(monitor:))
        return screenArrangements.depart(
            from: screen,
            engine: engine,
            workspaceId: workspaceId,
            focused: focusedToken(in: workspaceId)
        )
    }

    /// Runs once the display change is applied and the engine knows the new screen and its profile. The strip is
    /// rearranged in place and the focused window kept selected and scrolled into view without animating; the
    /// relayout the display change already schedules then draws it once.
    func arriveOnScreen(after departure: ScreenDeparture) {
        guard let controller else { return }
        let workspaceId = departure.workspaceId
        let screen = controller.workspaceManager.monitor(for: workspaceId).flatMap(ScreenIdentity.init(monitor:))
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, _, state, _, workingFrame, gaps, orientation in
            guard screenArrangements.arrive(departure, on: screen, engine: engine) != nil else { return }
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

    /// Re-tile all: the strip rearranged to the current screen's options in one animated undo step, the focused
    /// window kept and scrolled into view. The result is what this screen comes back to after a screen switch.
    func retileAll() {
        guard let controller,
              let engine = controller.niriEngine,
              let workspaceId = controller.activeWorkspace()?.id,
              !engine.isLiveColumnMoveActive(in: workspaceId),
              !engine.isLiveStackDropPending(in: workspaceId),
              !isMouseResizeUnderway(engine: engine)
        else { return }
        let screen = controller.workspaceManager.monitor(for: workspaceId).flatMap(ScreenIdentity.init(monitor:))
        _ = applyLayoutHistoryStep(in: workspaceId, keepingFocus: true, frontsRestoredWindow: false) { engine, wsId, focused in
            screenArrangements.retile(on: screen, engine: engine, workspaceId: wsId, focused: focused)
        }
    }
}
