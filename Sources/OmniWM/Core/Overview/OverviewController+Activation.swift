// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension OverviewController {
    func focusTargetWindow(_ handle: WindowHandle) {
        guard let workspaceId = activationWorkspaceId(for: handle) else { return }
        onActivateWindow?(handle, workspaceId)
    }

    func activateWorkspace(_ workspaceId: WorkspaceDescriptor.ID) {
        guard case .open = state, let wmController else { return }
        guard !hasActiveDragSession else { return }
        let workspaceManager = wmController.workspaceManager
        let previousWorkspaceId = workspaceManager.monitorForWorkspace(workspaceId)
            .flatMap { workspaceManager.activeWorkspace(on: $0.id)?.id }
        guard onActivateWorkspace?(workspaceId) == true else {
            dismiss(reason: .cancel, animated: true)
            return
        }
        refreshCachedOverviewProjection(
            affectedWorkspaceIds: Set([previousWorkspaceId, workspaceId].compactMap { $0 }),
            settledNiriFrames: true,
            revealingSelection: false
        )
        dismiss(reason: .workspaceActivation, animated: true)
    }

    /// Closing Overview on a selection picks it on the strip too: a window takes the selection off the desktop tile;
    /// the tile is selected there, scrolled into view before the zoom back so the cards land where the strip will be.
    func pickOnStrip(_ selection: OverviewSelection?) {
        guard let wmController, let event = selection?.stripSelectionEvent else { return }
        let handler = wmController.niriLayoutHandler
        guard case let .tileSelected(workspaceId) = event else {
            handler.noteDesktopTileSelection(event)
            return
        }
        handler.selectDesktopTile(in: workspaceId)
        refreshCachedOverviewProjection(
            affectedWorkspaceIds: [workspaceId],
            settledNiriFrames: true,
            revealingSelection: false
        )
    }

    func prepareActivation(_ handle: WindowHandle) {
        guard let wmController, let workspaceId = activationWorkspaceId(for: handle) else { return }
        let workspaceManager = wmController.workspaceManager
        let previousWorkspaceId = workspaceManager.monitorForWorkspace(workspaceId)
            .flatMap { workspaceManager.activeWorkspace(on: $0.id)?.id }
        onPrepareActivation?(handle, workspaceId)
        refreshCachedOverviewProjection(
            affectedWorkspaceIds: Set([previousWorkspaceId, workspaceId].compactMap { $0 }),
            selectedHandle: handle,
            settledNiriFrames: true
        )
    }

    func activationWorkspaceId(for handle: WindowHandle) -> WorkspaceDescriptor.ID? {
        guard let wmController,
              wmController.workspaceManager.handle(for: handle.id) === handle
        else { return nil }
        return wmController.workspaceManager.entry(for: handle)?.workspaceId
    }

    @discardableResult
    func closeWindow(_ handle: WindowHandle) -> Bool {
        guard case .open = state else { return false }
        return onCloseWindow?(handle) == true
    }
}
