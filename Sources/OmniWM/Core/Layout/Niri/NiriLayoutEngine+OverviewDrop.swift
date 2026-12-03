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
}

extension NiriLayoutEngine {
    /// Applies `drop` to the window `token`. Moving into or out of the desktop tile is part of the drop here; on commit
    /// the window's mode is changed first (which moves it the same way) and this then finds it already in place.
    @discardableResult
    func performOverviewDrop(
        _ drop: NiriOverviewDrop,
        token: WindowToken,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        let workspaceId = context.workspaceId
        guard let window = states[workspaceId]?.nodesByToken[token] else { return false }
        switch drop {
        case let .newColumn(before):
            if isInDesktopTile(window) { moveOutOfDesktopTile(window, in: workspaceId) }
            let index: Int
            if let before {
                guard let reference = states[workspaceId]?.nodesByToken[before],
                      let column = findColumn(containing: reference, in: workspaceId),
                      let columnIndex = columnIndex(of: column, in: workspaceId)
                else { return false }
                index = columnIndex
            } else {
                index = columns(in: workspaceId).count
            }
            return insertWindowInNewColumn(window, insertIndex: index, context: context, state: &state)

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
            guard isInDesktopTile(window) else { return false }
            window.tileFrame = relativeFrame
            window.tileArrivalSize = nil
            return true
        }
    }
}
