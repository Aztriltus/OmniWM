// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// What dropping a window in Overview does to the strip. The same operation solves the outcome preview (inside
/// `withHypothesis`) and commits the drop, so what is shown is what lands.
enum NiriOverviewDrop: Equatable {
    /// Its own column, before the column holding `before`, or at the end of the strip when nil.
    case newColumn(before: WindowToken?)
    /// Into the column of `target` (niri order: `.before` is above on screen); a tabbed column takes it as a tab.
    case beside(target: WindowToken, position: InsertPosition)
    /// Floating in the desktop tile, at `relativeFrame` (shares of the tile).
    case desktopTile(relativeFrame: CGRect)
    /// Its own column, right before the desktop tile (which may hold no window to name it by).
    case newColumnBeforeDesktopTile
    /// The desktop tile itself moves, before the column holding `before`, or to the end of the strip when nil.
    case moveDesktopTile(before: WindowToken?)
}

extension NiriOverviewDrop {
    /// The other window this drop names its place by, if any.
    var namedWindow: WindowToken? {
        switch self {
        case let .newColumn(before), let .moveDesktopTile(before): before
        case let .beside(target, _): target
        case .desktopTile, .newColumnBeforeDesktopTile: nil
        }
    }
}

extension NiriLayoutEngine {
    /// Applies `drop` to the window `token` (nil when the desktop tile itself is dragged). Moving into or out of the
    /// desktop tile is part of the drop here; on commit the window's mode is changed first (which moves it the same
    /// way) and this then finds it already in place.
    @discardableResult
    func performOverviewDrop(
        _ drop: NiriOverviewDrop,
        token: WindowToken?,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        let workspaceId = context.workspaceId
        if case let .moveDesktopTile(before) = drop {
            guard let tile = desktopTile(in: workspaceId) else { return false }
            var reference: NiriContainer?
            if let before {
                guard let node = states[workspaceId]?.nodesByToken[before],
                      let column = findColumn(containing: node, in: workspaceId), column !== tile
                else { return false }
                reference = column
            }
            return moveColumn(tile, before: reference, context: context, state: &state)
        }
        guard let token, let window = states[workspaceId]?.nodesByToken[token] else { return false }
        switch drop {
        case .moveDesktopTile:
            return false

        case .newColumnBeforeDesktopTile:
            guard let tile = desktopTile(in: workspaceId), !isInDesktopTile(window) else { return false }
            guard let source = findColumn(containing: window, in: workspaceId),
                  let index = columnIndex(of: tile, in: workspaceId)
            else { return false }
            // A window alone in the column right before the tile is already there.
            let keepsOwnColumn = source.children.count == 1
            if keepsOwnColumn, columnIndex(of: source, in: workspaceId) == index - 1 { return false }
            return insertWindowInNewColumn(
                window,
                insertIndex: index,
                context: context,
                state: &state,
                sizingPolicy: keepsOwnColumn ? .inheritSource : .workspaceDefault
            )

        case let .newColumn(before):
            let wasInTile = isInDesktopTile(window)
            // The column to insert before is found first: `before` can be the window being moved (the first member of
            // the tile, dropped in the gap left of it), which has left that column by the time it would be looked up.
            var referenceColumn: NiriContainer?
            if let before {
                guard let reference = states[workspaceId]?.nodesByToken[before],
                      let column = findColumn(containing: reference, in: workspaceId)
                else { return false }
                referenceColumn = column
            }
            if wasInTile { moveOutOfDesktopTile(window, in: workspaceId) }
            // A column holding only this window keeps its width; a window pulled out of a shared column or the tile
            // gets the opening width.
            let keepsOwnColumn = !wasInTile
                && findColumn(containing: window, in: workspaceId)?.children.count == 1
            let index: Int
            if let referenceColumn {
                // A tile emptied by the move is gone; the window then stands where the tile was.
                let ownColumn = findColumn(containing: window, in: workspaceId)
                guard let resolved = columnIndex(of: referenceColumn, in: workspaceId)
                    ?? ownColumn.flatMap({ columnIndex(of: $0, in: workspaceId) })
                else { return false }
                index = resolved
            } else {
                index = columns(in: workspaceId).count
            }
            return insertWindowInNewColumn(
                window,
                insertIndex: index,
                context: context,
                state: &state,
                sizingPolicy: keepsOwnColumn ? .inheritSource : .workspaceDefault
            )

        case let .beside(target, position):
            guard target != token, let targetWindow = states[workspaceId]?.nodesByToken[target],
                  !isInDesktopTile(targetWindow)
            else { return false }
            if isInDesktopTile(window) { moveOutOfDesktopTile(window, in: workspaceId) }
            return insertWindowByMove(
                sourceWindowId: window.id,
                targetWindowId: targetWindow.id,
                position: position,
                context: context,
                state: &state
            )

        case let .desktopTile(relativeFrame):
            guard relativeFrame.size.hasFinitePositiveDimensions(), relativeFrame.origin.x.isFinite,
                  relativeFrame.origin.y.isFinite
            else { return false }
            if !isInDesktopTile(window) {
                moveIntoDesktopTile(window, arrivalSize: window.frame?.size, in: workspaceId)
            }
            guard isInDesktopTile(window), let tile = window.parent as? NiriContainer else { return false }
            // Overview names the place as shares of the tile's card; the tile keeps it in points from its corner.
            if let rect = tile.frame ?? tile.renderedFrame, rect.width > 1, rect.height > 1 {
                window.tileFrame = DesktopTileGeometry.relative(
                    DesktopTileGeometry.denormalized(relativeFrame, in: rect), in: rect
                )
                window.tileArrivalSize = nil
            } else {
                window.tileFrame = nil
                window.tileArrivalSize = window.tileArrivalSize ?? window.frame?.size
            }
            window.tileArrivalOrigin = nil
            tile.desktopTileValidatedSize = nil
            return true
        }
    }
}
