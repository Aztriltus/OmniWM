// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

struct NiriInsertionTarget {
    let workspaceId: WorkspaceDescriptor.ID
    let selectedNodeId: NodeId?
    let focusedToken: WindowToken?
}

extension NiriLayoutEngine {
    func updateWindowConstraints(
        for token: WindowToken,
        constraints: WindowSizeConstraints,
        packingHints: ObservedPackingHints = .none,
        in workspaceId: WorkspaceDescriptor.ID,
        motion: MotionSnapshot
    ) {
        assertSanctionedMutation()
        guard let node = states[workspaceId]?.nodesByToken[token] else { return }
        let normalized = constraints.normalized()
        let column = node.parent as? NiriContainer
        if node.packingHints != packingHints {
            node.packingHints = packingHints
            column?.invalidateCachedPrimarySpans()
            requestAutoFit(in: workspaceId)
        }
        guard node.constraints != normalized else { return }
        node.constraints = normalized
        requestAutoFit(in: workspaceId)
        guard let column else { return }
        clampColumnHeightToBounds(column, in: workspaceId, motion: motion)
        clampColumnWidthToBounds(column, in: workspaceId, motion: motion)
    }

    func clampColumnHeightToBounds(
        _ column: NiriContainer,
        in workspaceId: WorkspaceDescriptor.ID,
        motion: MotionSnapshot
    ) {
        if let target = column.targetHeight {
            let clampedTarget = column.clampedToHeightBounds(target)
            if clampedTarget != target {
                column.animateHeightTo(
                    newHeight: clampedTarget,
                    clock: animationClock,
                    config: motion.scaled(windowMovementAnimationConfig),
                    displayRefreshRate: displayRefreshRate(in: workspaceId),
                    animated: motion.animationsEnabled
                )
            }
        } else if column.cachedHeight > 0 {
            column.cachedHeight = column.clampedToHeightBounds(column.cachedHeight)
        }
    }

    func clampColumnWidthToBounds(
        _ column: NiriContainer,
        in workspaceId: WorkspaceDescriptor.ID,
        motion: MotionSnapshot
    ) {
        let contentInset = tabContentInset(for: column)
        let current = column.targetWidth ?? column.cachedWidth
        guard column.targetWidth != nil || current > 0 else { return }
        let clamped = column.clampedToWidthBounds(current, contentInset: contentInset)
        let springs = column.targetWidth != nil || clamped > current + 0.5
        guard springs else {
            // The drawn width is worked out again from the column's share under the new bounds. Clamping the drawn
            // width instead kept a limit that no longer applies: a window that read as fixed-size while it was
            // opening (the app had not yet given it its resize controls) capped its new column at its own width,
            // and when the limit went the column stayed that narrow, under the opening width it was given.
            if column.fittedWidth == nil, column.liveSlotSpan == nil, !isInteractivelyResized(column, in: workspaceId) {
                column.cachedWidth = 0
            } else {
                column.cachedWidth = clamped
            }
            return
        }
        guard clamped != current else { return }
        column.animateWidthTo(
            newWidth: clamped,
            clock: animationClock,
            config: motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: workspaceId),
            animated: motion.animationsEnabled
        )
    }

    func addWindow(
        token: WindowToken,
        to workspaceId: WorkspaceDescriptor.ID,
        afterSelection selectedNodeId: NodeId?,
        focusedToken: WindowToken? = nil,
        containerSizingState: NiriContainerSizingState? = nil,
        placement: NiriColumnPlacement? = nil
    ) -> NiriWindow {
        let state = ensureState(for: workspaceId)
        if let existing = state.nodesByToken[token] {
            return existing
        }
        let root = state.root

        if let existingColumn = claimEmptyColumnIfWorkspaceEmpty(in: root) {
            initializeNewContainerSizing(existingColumn, in: workspaceId, initialState: containerSizingState)
            let windowNode = NiriWindow(token: token)
            existingColumn.appendChild(windowNode)
            state.index(windowNode)
            return windowNode
        }

        let opening = openingWindows.remove(token) != nil
        if opening, placement == nil, containerSizingState == nil,
           let focusedNode = focusedToken.flatMap({ state.nodesByToken[$0] })
           ?? selectedNodeId.flatMap({ root.findNode(by: $0) as? NiriWindow }),
           let windowNode = addWindowUnderFocusedRow(token, below: focusedNode, in: workspaceId)
        {
            return windowNode
        }

        let referenceColumn: NiriContainer? = if let focusedToken,
                                                 let focusedNode = state.nodesByToken[focusedToken],
                                                 let col = column(of: focusedNode)
        {
            col
        } else if let selId = selectedNodeId,
                  let selNode = root.findNode(by: selId),
                  let col = column(of: selNode)
        {
            col
        } else {
            root.columns.last
        }

        let newColumn = NiriContainer()
        initializeNewContainerSizing(newColumn, in: workspaceId, initialState: containerSizingState)
        if let placement {
            insertColumn(newColumn, at: placement, in: workspaceId)
        } else if let refCol = referenceColumn {
            root.insertAfter(newColumn, reference: refCol)
        } else {
            root.appendChild(newColumn)
        }

        let windowNode = NiriWindow(token: token)
        newColumn.appendChild(windowNode)

        state.index(windowNode)

        return windowNode
    }

    /// On a screen with 2 rows, a new window goes under the focused one while its column has room. Index 0 is the visual
    /// bottom of a column, so under means just before the focused window in the children.
    private func addWindowUnderFocusedRow(
        _ token: WindowToken,
        below focusedNode: NiriWindow,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NiriWindow? {
        let rows = screenProfile(in: workspaceId).rows
        guard let column = column(of: focusedNode),
              !column.isTabbed,
              !column.isDesktopTile,
              column.windowNodes.count < rows,
              let state = states[workspaceId]
        else { return nil }
        let windowNode = NiriWindow(token: token)
        column.insertBefore(windowNode, reference: focusedNode)
        state.index(windowNode)
        return windowNode
    }

    func noteOpeningWindow(_ token: WindowToken) {
        openingWindows.insert(token)
    }

    func workspaceIds(containing token: WindowToken) -> [WorkspaceDescriptor.ID] {
        states.compactMap { $0.value.nodesByToken[token] != nil ? $0.key : nil }
    }

    func workspaceIds() -> [WorkspaceDescriptor.ID] {
        Array(states.keys)
    }

    func findNode(for token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) -> NiriWindow? {
        states[workspaceId]?.nodesByToken[token]
    }

    func removeWindow(token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard let state = states[workspaceId],
              let node = state.nodesByToken[token],
              let column = node.parent as? NiriContainer else { return }
        let wasSingleWindow = singleWindowLayoutContext(in: workspaceId) != nil

        cancelInteractions(for: Set([node.id]), in: workspaceId)
        openingWindows.remove(token)
        if column.isDesktopTile, let placed = node.tileFrame {
            state.rememberDetachedTileFrame(placed, for: token)
        }
        column.adjustActiveTileIdxForRemoval(of: node)
        node.remove()
        state.unindex(node)
        if excludedTokensByWorkspace[workspaceId]?.remove(token) != nil,
           excludedTokensByWorkspace[workspaceId]?.isEmpty == true
        {
            excludedTokensByWorkspace.removeValue(forKey: workspaceId)
        }

        if column.displayMode == .tabbed, !column.children.isEmpty {
            column.clampActiveTileIdx()
            updateTabbedColumnVisibility(column: column)
        }

        if column.children.isEmpty, !column.isDesktopTile {
            let root = column.parent as? NiriRoot
            column.remove()

            if let root {
                for col in root.columns {
                    col.cachedWidth = 0
                }
            }
        }

        clearManualSpanOverridesOnSingleWindowEntry(in: workspaceId, wasSingleWindow: wasSingleWindow)
    }

    func clearManualSpanOverridesOnSingleWindowEntry(
        in workspaceId: WorkspaceDescriptor.ID,
        wasSingleWindow: Bool
    ) {
        guard !wasSingleWindow,
              let survivor = singleWindowLayoutContext(in: workspaceId)?.container else { return }
        survivor.hasManualSingleWindowWidthOverride = false
        survivor.hasManualSingleWindowHeightOverride = false
    }

    @discardableResult
    func rekeyWindow(
        from oldToken: WindowToken,
        to newToken: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> Bool {
        assertSanctionedMutation()
        guard oldToken != newToken else { return false }
        guard let state = states[workspaceId],
              state.nodesByToken[newToken] == nil,
              let node = state.nodesByToken.removeValue(forKey: oldToken)
        else {
            return false
        }

        node.token = newToken
        state.index(node)

        if var move = interactiveMove,
           move.workspaceId == workspaceId,
           move.windowId == node.id
        {
            move.windowToken = newToken
            interactiveMove = move
        }

        node.invalidateChildrenCache()
        return true
    }

    @discardableResult
    func syncWindows(
        _ tokens: [WindowToken],
        in workspaceId: WorkspaceDescriptor.ID,
        selectedNodeId: NodeId?,
        focusedToken: WindowToken? = nil,
        containerSizingStates: [WindowToken: NiriContainerSizingState]? = nil,
        unpositionedPlacements: [WindowToken: PersistedNiriPlacement]? = nil,
        desktopTileMembers: [WindowToken: CGRect]? = nil
    ) -> Set<WindowToken> {
        assertSanctionedMutation()
        let state = ensureState(for: workspaceId)

        let removedHandles = removeAbsentWindows(tokens, from: state, in: workspaceId)
        if let desktopTileMembers {
            reconcileDesktopTile(members: desktopTileMembers, tokens: tokens, in: workspaceId)
        }
        let target = NiriInsertionTarget(
            workspaceId: workspaceId,
            selectedNodeId: selectedNodeId,
            focusedToken: focusedToken
        )
        for token in tokens where state.nodesByToken[token] == nil {
            if let arrival = desktopTileMembers?[token] {
                addDesktopTileWindow(
                    token: token,
                    arrivalSize: arrival.size,
                    arrivalOrigin: arrival.size.width >= 1 && arrival.size.height >= 1 ? arrival.origin : nil,
                    to: workspaceId
                )
                continue
            }
            _ = addSyncedWindow(
                token, target: target, sizing: containerSizingStates?[token], restore: unpositionedPlacements?[token]
            )
        }
        if desktopTileMembers != nil { moveDesktopTileToRememberedEnd(in: workspaceId) }
        return removedHandles
    }

    func removeAbsentWindows(
        _ tokens: [WindowToken], from state: NiriWorkspaceState, in workspaceId: WorkspaceDescriptor.ID
    ) -> Set<WindowToken> {
        let currentIdSet = Set(tokens)
        var removedHandles = Set<WindowToken>()
        for window in state.root.allWindows where !currentIdSet.contains(window.token) {
            removedHandles.insert(window.token)
            removeWindow(token: window.token, in: workspaceId)
        }
        return removedHandles
    }

    func addSyncedWindow(
        _ token: WindowToken,
        target: NiriInsertionTarget,
        sizing: NiriContainerSizingState?,
        restore: PersistedNiriPlacement?
    ) -> NiriWindow {
        if restore != nil {
            openingWindows.remove(token)
        }
        let window = addWindow(
            token: token,
            to: target.workspaceId,
            afterSelection: target.selectedNodeId,
            focusedToken: target.focusedToken,
            containerSizingState: sizing
        )
        if let restore {
            applyPersistedWindowState(restore.window, to: window)
            if let column = window.parent as? NiriContainer {
                column.displayMode = restore.column.displayMode
                updateTabbedColumnVisibility(column: column)
            }
        }
        return window
    }

    func validateSelection(
        _ selectedNodeId: NodeId?,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NodeId? {
        // The first window on the strip; the desktop tile, first by default, may hold none.
        let firstWindow = columns(in: workspaceId).lazy.compactMap { $0.firstChild() }.first?.id
        guard let selectedId = selectedNodeId else {
            return firstWindow
        }

        guard let root = root(for: workspaceId),
              let existingNode = root.findNode(by: selectedId)
        else {
            return firstWindow
        }

        return existingNode.id
    }

    func fallbackSelectionOnRemoval(
        removing removingNodeId: NodeId,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NodeId? {
        guard let root = root(for: workspaceId),
              let removingNode = root.findNode(by: removingNodeId)
        else {
            return nil
        }

        if let nextSibling = removingNode.nextSibling() {
            return nextSibling.id
        }

        if let prevSibling = removingNode.prevSibling() {
            return prevSibling.id
        }

        let cols = columns(in: workspaceId)
        if let currentCol = column(of: removingNode),
           let currentIdx = cols.firstIndex(where: { $0 === currentCol })
        {
            if currentIdx > 0, let window = cols[currentIdx - 1].firstChild() {
                return window.id
            }
            if currentIdx < cols.count - 1, let window = cols[currentIdx + 1].firstChild() {
                return window.id
            }
        }

        for col in cols where col.id != column(of: removingNode)?.id {
            if let firstWindow = col.firstChild() {
                return firstWindow.id
            }
        }

        return nil
    }

    func updateFocusTimestamp(for nodeId: NodeId, in workspaceId: WorkspaceDescriptor.ID) {
        assertSanctionedMutation()
        guard let node = findNode(by: nodeId, in: workspaceId) as? NiriWindow else { return }
        node.lastFocusedTime = Date()
    }

    func updateFocusTimestamp(for token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) {
        guard let node = states[workspaceId]?.nodesByToken[token] else { return }
        node.lastFocusedTime = Date()
    }

}
