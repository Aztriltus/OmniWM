// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// The desktop tile as the strip's selection (`DesktopTileSelection`): selecting it and the shortcuts that act on it.
extension NiriLayoutEngine {
    /// Whether the strip's active column is the desktop tile.
    func isDesktopTileActive(state: ViewportState, in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        let columns = columns(in: workspaceId)
        return columns.indices.contains(state.activeColumnIndex) && columns[state.activeColumnIndex].isDesktopTile
    }

    /// Makes the desktop tile the strip's active column and scrolls it fully into view, the way focusing a column
    /// does. The strip's selected window becomes the tile's own (none when it is empty), so nothing that reads the
    /// selection pulls the strip back to another column; no window is focused or raised. Returns false when the strip
    /// has no tile.
    @discardableResult
    func selectDesktopTile(context: NiriInteractionContext, state: inout ViewportState) -> Bool {
        assertSanctionedMutation()
        guard let tile = desktopTile(in: context.workspaceId) else { return false }
        let member = projectedActiveWindow(in: tile, workspaceId: context.workspaceId)
            ?? projectedWindows(in: tile, workspaceId: context.workspaceId).first
        state.selectedNodeId = member?.id
        ensureSelectionVisible(node: tile, context: context, state: &state)
        return true
    }

    /// Runs `command` on the desktop tile, which stays the active column and in view. Returns whether the strip changed: a width step past
    /// either end of the screen's widths, or a move against the end of the strip, changes nothing.
    @discardableResult
    func performDesktopTileCommand(
        _ command: DesktopTileCommand,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        guard let tile = desktopTile(in: context.workspaceId) else { return false }
        let changed: Bool
        switch command {
        case let .stepWidth(wider):
            changed = stepContainerPrimarySpan(tile, wider: wider, context: context, state: &state)
        case .toggleFullWidth:
            toggleContainerFullPrimarySpan(tile, context: context, state: &state)
            changed = true
        case let .move(direction):
            changed = moveColumn(tile, direction: direction, context: context, state: &state)
            // A moved column is kept in view through its first window; an empty tile has none.
            if changed {
                ensureSelectionVisible(node: tile, context: context, state: &state)
            }
        }
        return changed
    }
}
