// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

extension OverviewStructuralActions {
    enum DragMutationOutcome {
        case changed(StructuralMutation)
        case placedFloating(StructuralMutation, CGRect)
        case unchanged
    }

    struct DragSession {
        let handle: WindowHandle
        let windowId: Int
        let workspaceId: WorkspaceDescriptor.ID
        let monitorId: Monitor.ID
        let startPoint: CGPoint
    }
}

extension OverviewStructuralActions {
    func performDragAction(session: DragSession, target: OverviewDragTarget) -> DragMutationOutcome {
        guard let entry = windowFacts.visibleManagedEntry(for: session.handle),
              entry.workspaceId == session.workspaceId,
              windowFacts.isStructurallyMutable(entry)
        else {
            return .unchanged
        }

        switch target {
        case let .floatingPlacement(destination, frame, _):
            guard entry.mode == .floating, !entry.isDesktopTileMember, frame.size.hasFinitePositiveDimensions(),
                  frame.origin.x.isFinite, frame.origin.y.isFinite
            else { return .unchanged }
            return placeFloatingWindow(session: session, destination: destination, frame: frame)

        case let .niriWindowInsert(targetWsId, targetHandle, position):
            if let outcome = dropTouchingDesktopTile(session: session, entry: entry, targetHandle: targetHandle) {
                return outcome
            }
            return insertWindow(
                session: session,
                target: target,
                targetWsId: targetWsId,
                targetHandle: targetHandle,
                position: position
            )

        case let .niriColumnInsert(targetWsId, insertIndex):
            if entry.isDesktopTileMember {
                // Out of the tile onto the strip: the window is tiled, in a new column where it was dropped.
                wmController?.toggleWindowFloating(entry.token)
            }
            return insertColumn(session: session, target: target, targetWsId: targetWsId, insertIndex: insertIndex)
        }
    }

    /// A tiled window dropped on a window of the desktop tile floats into the tile. A window of the tile dropped on a
    /// window, in the tile or on the strip, stays where it is.
    private func dropTouchingDesktopTile(
        session: DragSession,
        entry: WindowState,
        targetHandle: WindowHandle
    ) -> DragMutationOutcome? {
        guard let wmController,
              let targetEntry = windowFacts.visibleManagedEntry(for: targetHandle)
        else { return nil }
        if entry.isDesktopTileMember { return .unchanged }
        guard targetEntry.isDesktopTileMember, entry.mode == .tiling else { return nil }
        wmController.toggleWindowFloating(entry.token)
        return .changed(insertionMutation(session: session, destination: targetEntry.workspaceId))
    }

    private func placeFloatingWindow(
        session: DragSession,
        destination: OverviewFloatingDestination,
        frame: CGRect
    ) -> DragMutationOutcome {
        guard let wmController else { return .unchanged }
        switch destination {
        case let .workspace(workspaceId):
            guard wmController.workspaceManager.descriptor(for: workspaceId) != nil,
                  let monitor = wmController.workspaceManager.monitorForWorkspace(workspaceId)
            else { return .unchanged }
            let mutation = StructuralMutation(
                sourceWorkspaceId: session.workspaceId,
                destinationWorkspaceId: workspaceId,
                selectedHandle: session.handle,
                scrollWorkspaceId: nil
            )
            return .placedFloating(mutation, FloatingFrameGeometry.clamped(frame, in: monitor.visibleFrame))
        }
    }

    private func insertWindow(
        session: DragSession,
        target: OverviewDragTarget,
        targetWsId: WorkspaceDescriptor.ID,
        targetHandle: WindowHandle,
        position: InsertPosition
    ) -> DragMutationOutcome {
        guard let wmController else { return .unchanged }
        guard let targetEntry = windowFacts.visibleManagedEntry(for: targetHandle),
              windowFacts.isStructurallyMutable(targetEntry)
        else {
            return .unchanged
        }
        let niriPosition = overviewInsertPositionToNiri(position)
        guard wmController.niriLayoutHandler.insertWindow(
            handle: session.handle,
            targetHandle: targetHandle,
            position: niriPosition,
            in: targetWsId,
            source: .mouse
        ) else {
            return .unchanged
        }
        return .changed(insertionMutation(session: session, destination: targetWsId))
    }

    private func insertColumn(
        session: DragSession,
        target: OverviewDragTarget,
        targetWsId: WorkspaceDescriptor.ID,
        insertIndex: Int
    ) -> DragMutationOutcome {
        guard let wmController else { return .unchanged }
        guard wmController.niriLayoutHandler.insertWindowInNewColumn(
            handle: session.handle,
            insertIndex: insertIndex,
            in: targetWsId,
            sizingPolicy: .workspaceDefault,
            source: .mouse
        ) else {
            return .unchanged
        }
        return .changed(insertionMutation(session: session, destination: targetWsId))
    }

    private func insertionMutation(session: DragSession, destination: WorkspaceDescriptor.ID) -> StructuralMutation {
        StructuralMutation(
            sourceWorkspaceId: session.workspaceId,
            destinationWorkspaceId: destination,
            selectedHandle: session.handle,
            scrollWorkspaceId: destination
        )
    }

    func overviewInsertPositionToNiri(_ position: InsertPosition) -> InsertPosition {
        switch position {
        case .before:
            return .after
        case .after:
            return .before
        case .swap:
            return .swap
        }
    }

    func niriInsertPositionToOverview(_ position: InsertPosition) -> InsertPosition {
        overviewInsertPositionToNiri(position)
    }
}
