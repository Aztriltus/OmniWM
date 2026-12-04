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
        selectDesktopTileInPlace(tile, at: index, context: context, state: &state)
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
        // The tile is still the strip's selection, as the press made it; nothing else moved the strip meanwhile
        // (`holdsViewportForResize`), but should anything have made another column active, the release takes the
        // tile back where it is drawn rather than letting the strip scroll to that column.
        if let index = columns(in: context.workspaceId).firstIndex(where: { $0 === tile }) {
            selectDesktopTileInPlace(tile, at: index, context: context, state: &state)
        }
        // A left-edge drag settles keeping the right edge still, as it moved, unless the left edge was held at the
        // screen's left (`DesktopTileResizeViewport.leadingEdgeOffset`): then the left edge stays and the right moves.
        let keptTrailingEdge = resize.originalViewOffset.map { original in
            let followed = original + tile.cachedWidth - (resize.originalContainerSpan ?? tile.cachedWidth)
            return abs(state.viewOffset - followed) < 0.5
        } ?? false
        settleColumnOnScreenWidth(
            tile,
            keepingTrailingEdge: keptTrailingEdge,
            context: context,
            state: &state
        )
        // The strip comes to rest with the whole tile on screen when it fits, whichever edge was dragged.
        if let index = columns(in: context.workspaceId).firstIndex(where: { $0 === tile }),
           state.activeColumnIndex == index
        {
            let shown = DesktopTileResizeViewport.settledOffset(
                state.viewOffset,
                span: tile.targetWidth ?? tile.cachedWidth,
                viewSpan: context.workingFrame.width
            )
            if abs(shown - state.viewOffset) > 0.5 {
                state.animateToOffset(
                    shown,
                    motion: context.motion,
                    config: windowMovementAnimationConfig,
                    scale: displayScale(in: context.workspaceId)
                )
            }
            // The strip holds the place the release left it at, so idle relayouts keep it there rather than moving it
            // to a kind of place it held before the drag (re-centring the tile at its new width, say).
            let strip = ViewportState.restStrip(
                columns(in: context.workspaceId),
                context: context,
                scale: displayScale(in: context.workspaceId),
                viewFrame: monitorForWorkspace(context.workspaceId)?.frame
            )
            state.noteRest(StripRest.kind(at: strip.columns[index].position + state.viewOffset, of: index, in: strip))
        }
        tile.desktopTileValidatedSize = nil
        if let before = start.before {
            recordLayoutChange(in: context.workspaceId, since: before)
        }
        NiriLayoutTrace.record(.resize, workspaceId: context.workspaceId, "end desktop-tile")
        return true
    }

    /// Makes the tile the active column without moving anything on screen, and the strip's selected window the
    /// tile's own (none when it is empty).
    private func selectDesktopTileInPlace(
        _ tile: NiriContainer, at index: Int, context: NiriInteractionContext, state: inout ViewportState
    ) {
        let workspaceId = context.workspaceId
        if state.activeColumnIndex != index {
            let columns = columns(in: workspaceId)
            let viewPosition = columnX(at: state.activeColumnIndex, columns: columns, gaps: context.gaps)
                + state.viewOffset
            state.activeColumnIndex = index
            state.jumpOffset(to: viewPosition - columnX(at: index, columns: columns, gaps: context.gaps))
        }
        state.selectedNodeId = (projectedActiveWindow(in: tile, workspaceId: workspaceId)
            ?? projectedWindows(in: tile, workspaceId: workspaceId).first)?.id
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
        if let index = columns(in: context.workspaceId).firstIndex(where: { $0 === tile }) {
            selectDesktopTileInPlace(tile, at: index, context: context, state: &state)
        }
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

/// Where the strip stands while the desktop tile's edge is dragged and once it settles. Pure. Offsets are the
/// strip's `viewOffset` with the tile as the active column, so the tile's left edge is at `-offset` from the left of
/// the working area.
///
/// - Right edge: the offset does not change, so the tile's left edge stays exactly where it is on screen and only the
///   right edge (and the columns after it) moves.
/// - Left edge: the offset follows the width change, so the right edge stays where it is and the left edge moves,
///   until the left edge reaches the left of the working area. A tile whose left edge is already there (the first
///   column at the start of the strip) would otherwise grow off screen with nothing visible changing; from there it
///   grows to the right instead.
enum DesktopTileResizeViewport {
    /// The offset for a left-edge drag that has changed the tile's width by `growth` points since the press.
    static func leadingEdgeOffset(original: CGFloat, growth: CGFloat) -> CGFloat {
        min(original + growth, max(original, 0))
    }

    /// The offset the strip rests at after the drag: unchanged when the whole tile (`span` wide) is on screen or
    /// cannot fit; otherwise the least scroll that brings it fully on screen.
    static func settledOffset(_ offset: CGFloat, span: CGFloat, viewSpan: CGFloat) -> CGFloat {
        guard span > 0, span <= viewSpan else { return offset }
        let left = -offset
        if left < 0 { return 0 }
        if left + span > viewSpan { return span - viewSpan }
        return offset
    }
}
