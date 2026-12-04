// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Dragging the left or right edge of the desktop tile's frame. It is the interactive column resize a window's edge
/// starts (`interactiveResize`, `interactiveResizeUpdate`, `settleColumnOnScreenWidth`), with the tile itself as the
/// resized node: the width follows the pointer, a left-edge drag keeps the right edge still, and the release settles on
/// the nearest of the screen's widths the tile's windows fit in. One undo step; Escape puts the width back.
extension NiriLayoutEngine {
    /// Whether the edge of the tile's frame is being dragged.
    func isDesktopTileResizing(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard let resize = interactiveResize, resize.workspaceId == workspaceId else { return false }
        return resize.desktopTileStart != nil
    }

    /// Starts the drag at `location` (screen points; only the horizontal distance from it is read). The tile becomes
    /// the strip's active column without anything moving on screen, so the press also selects it. False while another
    /// resize or move is in progress, or when the strip has no tile.
    @discardableResult
    func beginDesktopTileResize(
        edge: DesktopTileFrameEdge,
        at location: CGPoint,
        focused: WindowToken?,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        let workspaceId = context.workspaceId
        guard interactiveResize == nil, interactiveMove == nil, context.orientation == .horizontal,
              !isLiveColumnMoveActive(in: workspaceId),
              let tile = desktopTile(in: workspaceId)
        else { return false }
        let columns = columns(in: workspaceId)
        guard let index = columns.firstIndex(where: { $0 === tile }) else { return false }
        for column in columns where column.cachedWidth <= 0 {
            column.resolveAndCacheWidth(
                workingAreaWidth: context.workingFrame.width,
                gaps: context.gaps,
                contentInset: tabContentInset(for: column)
            )
        }
        let before = layoutSnapshot(in: workspaceId, focused: focused)
        let startWidth = tile.targetWidth ?? tile.cachedWidth
        guard startWidth > 0 else { return false }
        // Settle any running width animation where it is drawn, then make the tile active in place.
        tile.widthAnimation = nil
        tile.targetWidth = nil
        tile.cachedWidth = startWidth
        let viewPosition = columnX(at: state.activeColumnIndex, columns: columns, gaps: context.gaps) + state.viewOffset
        state.activeColumnIndex = index
        state.jumpOffset(to: viewPosition - columnX(at: index, columns: columns, gaps: context.gaps))
        state.selectedNodeId = (projectedActiveWindow(in: tile, workspaceId: workspaceId)
            ?? projectedWindows(in: tile, workspaceId: workspaceId).first)?.id
        let sizing = containerSizingState(for: tile)
        interactiveResize = InteractiveResize(
            windowId: tile.id,
            workspaceId: workspaceId,
            originalContainerSpan: startWidth,
            originalWindowBaseline: nil,
            edges: edge == .left ? .left : .right,
            startMouseLocation: location,
            columnIndex: index,
            orientation: .horizontal,
            originalViewOffset: edge == .left ? state.viewOffset : nil,
            desktopTileStart: DesktopTileResizeStart(sizing: sizing, viewOffset: state.viewOffset, before: before)
        )
        NiriLayoutTrace.record(.resize, workspaceId: workspaceId, "begin desktop-tile edge=\(edge)")
        return true
    }

    /// Ends the drag: the tile settles, animated, on the nearest of the screen's widths at least as wide as its windows'
    /// minimum widths; its windows are checked against it once, at that width. Recorded as one undo step. Returns
    /// whether a tile drag was ended.
    @discardableResult
    func endDesktopTileResize(context: NiriInteractionContext, state: inout ViewportState) -> Bool {
        assertSanctionedMutation()
        guard let resize = interactiveResize, resize.workspaceId == context.workspaceId,
              let start = resize.desktopTileStart
        else { return false }
        interactiveResize = nil
        guard let tile = desktopTile(in: context.workspaceId) else { return true }
        settleColumnOnScreenWidth(
            tile,
            keepingTrailingEdge: resize.originalViewOffset != nil,
            context: context,
            state: &state
        )
        tile.desktopTileValidatedSize = nil
        if let before = start.before {
            recordLayoutChange(in: context.workspaceId, since: before)
        }
        NiriLayoutTrace.record(.resize, workspaceId: context.workspaceId, "end desktop-tile")
        return true
    }

    /// Escape during the drag: the tile goes back to the width it had at the press, animated, and the strip to where
    /// it was. Nothing is recorded.
    @discardableResult
    func cancelDesktopTileResize(context: NiriInteractionContext, state: inout ViewportState) -> Bool {
        assertSanctionedMutation()
        guard let resize = interactiveResize, resize.workspaceId == context.workspaceId,
              let start = resize.desktopTileStart
        else { return false }
        interactiveResize = nil
        guard let tile = desktopTile(in: context.workspaceId) else { return true }
        let drawn = tile.cachedWidth
        applyContainerSizingState(start.sizing, to: tile)
        let restored = tile.resolvedWidthPixels(
            tile.isFullWidth ? .proportion(1) : tile.width,
            availableSpan: context.workingFrame.width,
            gaps: context.gaps,
            contentInset: 0
        )
        tile.cachedWidth = drawn > 0 ? drawn : restored
        tile.animateWidthTo(
            newWidth: restored,
            clock: animationClock,
            config: context.motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: context.workspaceId),
            animated: context.motion.animationsEnabled && drawn > 0
        )
        if abs(state.viewOffset - start.viewOffset) > 0.5 {
            state.animateToOffset(
                start.viewOffset,
                motion: context.motion,
                config: windowMovementAnimationConfig,
                scale: displayScale(in: context.workspaceId)
            )
        }
        NiriLayoutTrace.record(.resize, workspaceId: context.workspaceId, "cancel desktop-tile")
        return true
    }
}
