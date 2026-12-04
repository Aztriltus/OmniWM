// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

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
    /// Commits a drop with the engine operation its outcome preview was solved with. A drop into or out of the desktop
    /// tile first changes the window's mode, which moves it the same way the preview did.
    func performOverviewDrop(session: DragSession, drop: NiriOverviewDrop) -> DragMutationOutcome {
        guard let wmController,
              let entry = windowFacts.visibleManagedEntry(for: session.handle),
              entry.workspaceId == session.workspaceId,
              windowFacts.isStructurallyMutable(entry)
        else { return .unchanged }
        // The window the drop names its place by may have closed during the drag. Nothing is changed then: the mode
        // switch below cannot be taken back, so the drop is refused before it.
        if let named = drop.namedWindow,
           wmController.niriEngine?.findNode(for: named, in: session.workspaceId) == nil
        {
            return .unchanged
        }
        let intoTile = if case .desktopTile = drop { true } else { false }
        var changed = false
        if intoTile != entry.isDesktopTileMember {
            // The toggle reports `.executed` even when it returned early (a rule that refuses, no geometry yet), so
            // the window's mode is read back; a switch that did nothing leaves the drop unchanged.
            guard wmController.toggleWindowFloating(entry.token) == .executed,
                  wmController.workspaceManager.entry(for: entry.token)?.isDesktopTileMember == intoTile
            else { return .unchanged }
            changed = true
        }
        if wmController.niriLayoutHandler.commitOverviewDrop(drop, token: entry.token, in: session.workspaceId) {
            changed = true
        }
        guard changed else { return .unchanged }
        return .changed(StructuralMutation(
            sourceWorkspaceId: session.workspaceId,
            destinationWorkspaceId: session.workspaceId,
            selectedHandle: session.handle,
            scrollWorkspaceId: session.workspaceId
        ))
    }
}
