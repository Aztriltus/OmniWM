// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// The desktop tile as the strip's selection: a press on its empty area or a pick in Overview selects it, and the
/// width and move shortcuts then act on it, empty or not. Selecting it never focuses or raises a window, so the app the
/// user was in stays active.
extension NiriLayoutHandler {
    /// Selects the desktop tile of the strip shown on `monitorId`.
    func selectDesktopTile(onMonitor monitorId: Monitor.ID) {
        guard let controller,
              let workspaceId = controller.workspaceManager.activeWorkspaceOrFirst(on: monitorId)?.id
        else { return }
        selectDesktopTile(in: workspaceId)
    }

    /// Selects the tile and scrolls the strip so it is fully in view, as focusing a column does.
    func selectDesktopTile(in workspaceId: WorkspaceDescriptor.ID) {
        guard let controller, let engine = controller.niriEngine, engine.desktopTile(in: workspaceId) != nil
        else { return }
        var selected = false
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, motion, state, _, workingFrame, gaps, orientation in
            selected = engine.selectDesktopTile(
                context: NiriInteractionContext(
                    workspaceId: wsId, motion: motion, workingFrame: workingFrame, gaps: gaps, orientation: orientation
                ),
                state: &state
            )
            if selected {
                startScrollAnimationIfNeeded(for: wsId, state: state, engine: engine)
            }
        }
        guard selected else { return }
        noteDesktopTileSelection(.tileSelected(workspaceId))
        requestLayoutCommandRelayout(in: workspaceId)
    }

    /// Applies a selection event (a window focused or pressed, a swipe settled) and redraws the frame if it changed.
    func noteDesktopTileSelection(_ event: DesktopTileSelection.Event) {
        guard desktopTileSelection.apply(event) else { return }
        controller?.surfaceReconciler.noteWorldChanged()
    }

    /// Whether the tile of `workspaceId` is selected: chosen, and still the strip's active column.
    func isDesktopTileSelected(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard desktopTileSelection.workspaceId == workspaceId, let controller, let engine = controller.niriEngine
        else { return false }
        return desktopTileSelection.isSelected(
            in: workspaceId,
            activeColumnIsTile: engine.isDesktopTileActive(
                state: controller.workspaceManager.niriViewportState(for: workspaceId),
                in: workspaceId
            )
        )
    }

    /// Whether the strip's selection must not be handed to the window macOS reports focused by focus recovery
    /// (`WMController.ensureFocusedTokenValid`): the tile is selected, the strip rests on the empty tile (a swipe
    /// settled there), or an edge is being dragged. Only the documented ways move the selection off the tile.
    func holdsStripSelection(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard let controller, let engine = controller.niriEngine else { return false }
        return isDesktopTileSelected(in: workspaceId)
            || engine.holdsViewportForResize(in: workspaceId)
            || engine.restsOnEmptyDesktopTile(
                state: controller.workspaceManager.niriViewportState(for: workspaceId),
                in: workspaceId
            )
    }

    /// The strip whose desktop tile is selected, when it is the one shortcuts act on.
    func selectedDesktopTileWorkspaceId() -> WorkspaceDescriptor.ID? {
        guard let workspaceId = controller?.activeWorkspace()?.id, isDesktopTileSelected(in: workspaceId)
        else { return nil }
        return workspaceId
    }

    /// Runs a shortcut routed to the selected tile (`DesktopTileShortcutRoute`). Undo and redo keep the tile selected
    /// and focus no window.
    func performDesktopTileShortcut(_ route: DesktopTileShortcutRoute, in workspaceId: WorkspaceDescriptor.ID) {
        switch route {
        case let .tile(command):
            performDesktopTileCommand(command, in: workspaceId)
        case let .history(direction):
            guard stepLayoutHistory(direction, in: workspaceId, keepingFocus: true) else { return }
            selectDesktopTile(in: workspaceId)
        case .ignored,
             .unchanged:
            break
        }
    }

    private func performDesktopTileCommand(_ command: DesktopTileCommand, in workspaceId: WorkspaceDescriptor.ID) {
        var changed = false
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, motion, state, _, workingFrame, gaps, orientation in
            let oldFrames = engine.captureWindowFrames(in: wsId)
            changed = engine.performDesktopTileCommand(
                command,
                context: NiriInteractionContext(
                    workspaceId: wsId, motion: motion, workingFrame: workingFrame, gaps: gaps, orientation: orientation
                ),
                state: &state
            )
            guard changed else { return }
            if case .move = command {
                _ = engine.triggerMoveAnimations(
                    in: wsId, oldFrames: oldFrames, newFrames: engine.captureWindowFrames(in: wsId), motion: motion
                )
            }
            let operation: LayoutOperation = if case .move = command { .columnMoved } else { .containerPrimarySpanChanged }
            recordLayoutOperation(operation, in: wsId)
            startScrollAnimationIfNeeded(for: wsId, state: state, engine: engine)
        }
        if changed {
            requestLayoutCommandRelayout(in: workspaceId)
        }
    }
}
