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
