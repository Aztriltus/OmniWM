// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension WorkspaceManager {
    func indexWindowFocusRanks(into ranks: inout [WindowToken: Int]) {
        Self.indexWindowFocusRanks(focusSession.windowFocusHistory, into: &ranks)
    }

    private static func indexWindowFocusRanks(
        _ history: borrowing [WindowToken],
        into ranks: inout [WindowToken: Int]
    ) {
        ranks.removeAll(keepingCapacity: true)
        let tokens = history.span
        ranks.reserveCapacity(tokens.count)
        for rank in tokens.indices {
            let token = tokens[rank]
            if ranks[token] == nil { ranks[token] = rank }
        }
    }

    var interactionMonitorId: Monitor.ID? {
        focusSessionSnapshot.interactionMonitorId
    }

    var previousInteractionMonitorId: Monitor.ID? {
        focusSessionSnapshot.previousInteractionMonitorId
    }

    var selectedManagedToken: WindowToken? {
        focusSessionSnapshot.selectedManagedToken
    }

    var nativeFocusOwner: NativeFocusOwner {
        focusSession.nativeFocusOwner
    }

    var nativeManagedFocusToken: WindowToken? {
        focusSessionSnapshot.nativeFocusOwner.managedToken
    }

    var lastTiledFocusedToken: WindowToken? {
        focusSessionSnapshot.lastTiledFocusedToken
    }

    var windowFocusRecencyOrder: [WindowToken] {
        var candidates = [selectedManagedToken].compactMap { $0 }
        candidates.append(contentsOf: focusSessionSnapshot.windowFocusHistory)
        candidates.append(contentsOf: focusSessionSnapshot.tiledFocusHistory)
        let workspaceOrder = focusSessionSnapshot.lastFocusedByWorkspace.keys.sorted {
            $0.uuidString < $1.uuidString
        }
        candidates.append(contentsOf: workspaceOrder.compactMap {
            focusSessionSnapshot.lastFocusedByWorkspace[$0]
        })

        var seen = Set<WindowToken>()
        return candidates.filter { seen.insert($0).inserted }
    }

    var selectedManagedHandle: WindowHandle? {
        selectedManagedToken.flatMap { windowQueries.handle(for: $0) }
    }

    var pendingFocusedToken: WindowToken? {
        focusSession.pendingManagedFocus.token
    }

    var pendingFocusedHandle: WindowHandle? {
        pendingFocusedToken.flatMap { windowQueries.handle(for: $0) }
    }

    var pendingFocusedWorkspaceId: WorkspaceDescriptor.ID? {
        focusSessionSnapshot.pendingManagedFocus.workspaceId
    }

    var pendingFocusedMonitorId: Monitor.ID? {
        focusSessionSnapshot.pendingManagedFocus.monitorId
    }
}
