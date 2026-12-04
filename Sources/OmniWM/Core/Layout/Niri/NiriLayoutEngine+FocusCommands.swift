// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    func focusTarget(
        direction: Direction,
        currentSelection: NiriNode,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> NiriNode? {
        assertSanctionedMutation()
        if direction.primaryStep(for: context.orientation) != nil {
            return moveSelectionCrossContainer(
                direction: direction,
                currentSelection: currentSelection,
                context: context,
                state: &state,
                orientation: context.orientation
            )
        }

        let target = moveSelectionWithinContainer(
            direction: direction,
            currentSelection: currentSelection,
            orientation: context.orientation,
            workspaceId: context.workspaceId
        )

        if let target {
            ensureSelectionVisible(
                node: target,
                context: context,
                state: &state
            )
        }
        return target
    }

    private func focusColumnByIndex(
        _ targetIndex: Int,
        currentSelection: NiriNode,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> NiriNode? {
        let columns = projectedColumns(in: context.workspaceId)
        guard columns.indices.contains(targetIndex) else { return nil }

        if let currentWindow = currentSelection as? NiriWindow,
           !isExcludedFromProjection(currentWindow.token, in: context.workspaceId),
           let currentColumn = column(of: currentSelection)
        {
            updateActiveTileIdx(for: currentSelection.id, in: currentColumn)
        }

        state.activatePrevColumnOnRemoval = nil

        let targetColumn = columns[targetIndex]
        let windows = targetColumn.windows
        guard !windows.isEmpty else { return nil }

        let target = projectedActiveWindow(in: targetColumn) ?? windows[0]
        ensureSelectionVisible(
            node: target,
            context: context,
            state: &state
        )
        return target
    }

    func focusColumn(
        _ columnIndex: Int,
        currentSelection: NiriNode,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> NiriNode? {
        assertSanctionedMutation()
        return focusColumnByIndex(
            columnIndex,
            currentSelection: currentSelection,
            context: context,
            state: &state
        )
    }

}
