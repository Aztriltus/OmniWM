// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

enum NiriColumnPlacement: Equatable, Sendable {
    case append
    case position(Int)
}

extension NiriLayoutEngine {
    func insertColumn(
        _ column: NiriContainer,
        at placement: NiriColumnPlacement,
        in workspaceId: WorkspaceDescriptor.ID
    ) {
        guard let root = root(for: workspaceId) else { return }
        if case let .position(position) = placement {
            let projected = projectedColumns(in: workspaceId)
            if projected.indices.contains(position) {
                root.insertChild(column, at: projected[position].durableIndex)
                return
            }
        }
        root.appendChild(column)
    }

    func removeWorkspaceState(_ workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        cancelInteractions(in: workspaceId)
        for niriMonitor in monitors.values {
            niriMonitor.workspaceRoots.removeValue(forKey: workspaceId)
        }
        if states.removeValue(forKey: workspaceId)?.fullSpanViewportRestore != nil {
            fullSpanViewportRestoreCount -= 1
        }
        excludedTokensByWorkspace.removeValue(forKey: workspaceId)
    }
}
