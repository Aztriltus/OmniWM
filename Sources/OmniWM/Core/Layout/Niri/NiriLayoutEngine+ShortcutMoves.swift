// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// What a Shift+arrow shortcut did to the strip.
enum NiriShortcutMove: Equatable {
    case columnMoved
    case windowExpelled
    case windowMovedInColumn
    case windowJoinedColumn
}

extension NiriLayoutEngine {
    /// Shift+Left / Shift+Right. A window alone in its column moves the column one place; a window
    /// sharing a column leaves it for a new column of its own on that side.
    func shortcutMoveSideways(
        _ window: NiriWindow,
        direction: Direction,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> NiriShortcutMove? {
        assertSanctionedMutation()
        guard direction == .left || direction == .right,
              let column = findColumn(containing: window, in: context.workspaceId)
        else { return nil }
        // The desktop tile always moves whole: its windows never leave it by a move.
        if !column.isDesktopTile, projectedWindows(in: column, workspaceId: context.workspaceId).count > 1 {
            return expelWindow(window, to: direction, context: context, state: &state) ? .windowExpelled : nil
        }
        return moveColumn(column, direction: direction, context: context, state: &state) ? .columnMoved : nil
    }

    /// Shift+Up / Shift+Down. A window sharing a column moves up or down within it. A window alone
    /// joins the column on its left (on its right when there is none): at the top for Up, at the
    /// bottom for Down.
    func shortcutMoveVertically(
        _ window: NiriWindow,
        direction: Direction,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> NiriShortcutMove? {
        assertSanctionedMutation()
        guard let step = direction.secondaryStep(for: .horizontal),
              let column = findColumn(containing: window, in: context.workspaceId),
              !column.isDesktopTile
        else { return nil }
        if projectedWindows(in: column, workspaceId: context.workspaceId).count > 1 {
            return moveWindowWithinContainer(window, step: step, in: context.workspaceId)
                ? .windowMovedInColumn : nil
        }
        let columns = projectedColumns(in: context.workspaceId)
        guard let index = columns.firstIndex(where: { $0.column === column }) else { return nil }
        // A tiled window never joins the desktop tile by a move.
        let joinable = { (candidate: Int) in
            columns.indices.contains(candidate) && !columns[candidate].column.isDesktopTile
        }
        let neighbourIndex = joinable(index - 1) ? index - 1 : index + 1
        guard joinable(neighbourIndex) else { return nil }
        // Index 0 is the visual bottom of a column.
        let insertion: TargetColumnInsertionPolicy = direction == .up ? .append : .visualBottom
        return consumeWindow(
            window,
            into: columns[neighbourIndex].column,
            enteringFrom: neighbourIndex < index ? .right : .left,
            insertion: insertion,
            context: context,
            state: &state
        ) ? .windowJoinedColumn : nil
    }
}
