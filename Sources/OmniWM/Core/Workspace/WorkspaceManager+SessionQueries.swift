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

    func mostRecentlyFocusedTiledToken(excluding token: WindowToken) -> WindowToken? {
        focusSessionSnapshot.tiledFocusHistory.first { candidate in
            candidate != token && (windowMode(for: candidate) ?? .tiling) == .tiling && entry(for: candidate) != nil
        }
    }

    func mostRecentlyFocusedHandle(forPid pid: pid_t) -> WindowHandle? {
        let entries = entries(forPid: pid).filter { $0.layoutReason == .standard }
        let eligibleTokens = Set(entries.map(\.token))
        guard !eligibleTokens.isEmpty else { return nil }

        func handleIfEligible(_ token: WindowToken?) -> WindowHandle? {
            guard let token, eligibleTokens.contains(token) else { return nil }
            return handle(for: token)
        }

        if let handle = handleIfEligible(selectedManagedToken) { return handle }
        for token in focusSessionSnapshot.windowFocusHistory {
            if let handle = handleIfEligible(token) { return handle }
        }
        if let interactionMonitorId,
           let workspaceId = activeWorkspace(on: interactionMonitorId)?.id,
           let handle = handleIfEligible(focusSessionSnapshot.lastFocusedByWorkspace[workspaceId])
        {
            return handle
        }
        for monitor in monitors where monitor.id != interactionMonitorId {
            if let workspaceId = activeWorkspace(on: monitor.id)?.id,
               let handle = handleIfEligible(focusSessionSnapshot.lastFocusedByWorkspace[workspaceId])
            {
                return handle
            }
        }
        for workspaceId in focusSessionSnapshot.lastFocusedByWorkspace.keys.sorted(by: {
            $0.uuidString < $1.uuidString
        }) {
            if let handle = handleIfEligible(focusSessionSnapshot.lastFocusedByWorkspace[workspaceId]) {
                return handle
            }
        }
        return entries.min { $0.windowId < $1.windowId }.flatMap { handle(for: $0.token) }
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
