// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Dragging the left or right edge of the desktop tile's frame on the desktop (`DesktopTileFrameClickView`). The
/// engine runs it as an interactive column resize of the tile (`NiriLayoutEngine+DesktopTileResize`); each pointer
/// move lays the strip out again the way a window-edge resize does (`renderInteractiveResize`).
extension NiriLayoutHandler {
    func handleDesktopTileEdgeDrag(_ drag: DesktopTileFrameEdgeDrag, onMonitor monitorId: Monitor.ID) {
        switch drag {
        case let .began(edge, location):
            beginDesktopTileResize(edge: edge, at: location, onMonitor: monitorId)
        case let .moved(location):
            updateDesktopTileResize(to: location)
        case .ended:
            finishDesktopTileResize(cancelled: false)
        case .cancelled:
            finishDesktopTileResize(cancelled: true)
        }
    }

    private func desktopTileResizeWorkspaceId() -> WorkspaceDescriptor.ID? {
        guard let engine = controller?.niriEngine, let resize = engine.interactiveResize,
              resize.desktopTileStart != nil
        else { return nil }
        return resize.workspaceId
    }

    private func beginDesktopTileResize(edge: DesktopTileFrameEdge, at location: CGPoint, onMonitor monitorId: Monitor.ID) {
        guard let controller, let engine = controller.niriEngine,
              let workspaceId = controller.workspaceManager.activeWorkspaceOrFirst(on: monitorId)?.id,
              engine.desktopTile(in: workspaceId) != nil,
              !isStripBeingDragged
        else { return }
        cancelActiveAnimations(for: workspaceId)
        var began = false
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, motion, state, _, workingFrame, gaps, orientation in
            began = engine.beginDesktopTileResize(
                edge: edge,
                at: location,
                focused: focusedToken(in: wsId),
                context: NiriInteractionContext(
                    workspaceId: wsId, motion: motion, workingFrame: workingFrame, gaps: gaps, orientation: orientation
                ),
                state: &state
            )
        }
        guard began else { return }
        // A press on an edge selects the tile too; it is already the active column, in place.
        noteDesktopTileSelection(.tileSelected(workspaceId))
        controller.layoutRefreshController.renderInteractiveResize(for: workspaceId)
    }

    private func updateDesktopTileResize(to location: CGPoint) {
        guard let controller, let engine = controller.niriEngine,
              let workspaceId = desktopTileResizeWorkspaceId(),
              let monitor = controller.workspaceManager.monitor(for: workspaceId)
        else { return }
        let geometry = controller.niriInteractionGeometry(for: monitor)
        var changed = false
        controller.workspaceManager.withEngineMutationScope(in: workspaceId, label: "desktop_tile_resize") {
            changed = engine.interactiveResizeUpdate(
                currentLocation: location,
                monitorFrame: geometry.workingFrame,
                gaps: LayoutGaps(horizontal: geometry.innerGap, vertical: geometry.innerGap),
                viewportState: { mutate in
                    controller.workspaceManager.withNiriViewportState(for: workspaceId, mutate)
                }
            )
        }
        if changed {
            controller.layoutRefreshController.renderInteractiveResize(for: workspaceId)
        }
    }

    private func finishDesktopTileResize(cancelled: Bool) {
        guard let controller, let workspaceId = desktopTileResizeWorkspaceId() else { return }
        var finished = false
        withNiriWorkspaceContext(for: workspaceId) { engine, wsId, motion, state, _, workingFrame, gaps, orientation in
            let context = NiriInteractionContext(
                workspaceId: wsId, motion: motion, workingFrame: workingFrame, gaps: gaps, orientation: orientation
            )
            finished = cancelled
                ? engine.cancelDesktopTileResize(context: context, state: &state)
                : engine.endDesktopTileResize(context: context, state: &state)
            if finished {
                startScrollAnimationIfNeeded(for: wsId, state: state, engine: engine)
            }
        }
        if !finished {
            // The drag was already gone (a window it relied on closed): drop what is left of it.
            controller.niriEngine?.clearInteractiveResize()
        }
        recordLayoutOperation(.containerPrimarySpanChanged, in: workspaceId)
        requestLayoutCommandRelayout(in: workspaceId)
    }
}
