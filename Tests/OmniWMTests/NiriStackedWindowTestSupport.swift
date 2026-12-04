// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM

extension NiriLayoutEngine {
    func attachTransferredWindow(
        _ window: NiriWindow,
        stackedWith target: NiriWindow,
        after: Bool,
        in workspaceId: WorkspaceDescriptor.ID,
        state: inout ViewportState
    ) {
        assertSanctionedMutation()
        if let stale = states[workspaceId]?.nodesByToken[window.token], stale !== window {
            removeWindow(token: window.token, in: workspaceId)
        }
        guard let column = findColumn(containing: target, in: workspaceId),
              let targetIndex = column.children.firstIndex(where: { $0 === target })
        else {
            let workspaceState = ensureState(for: workspaceId)
            let column = claimEmptyColumnIfWorkspaceEmpty(in: workspaceState.root) ?? NiriContainer()
            if column.parent == nil { workspaceState.root.appendChild(column) }
            initializeNewContainerSizing(column, in: workspaceId, initialState: nil)
            column.appendChild(window)
            workspaceState.index(window)
            column.setActiveTileIdx(0)
            updateTabbedColumnVisibility(column: column)
            state.selectedNodeId = window.id
            return
        }
        column.insertChild(window, at: after ? targetIndex + 1 : targetIndex)
        window.size = 1.0
        window.height = .default
        ensureState(for: workspaceId).index(window)
        activateWindow(window.id, in: workspaceId)
        state.selectedNodeId = window.id
    }
}
