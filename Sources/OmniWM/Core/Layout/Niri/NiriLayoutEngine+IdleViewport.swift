// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// What an idle relayout does with the strip's selection and viewport once windows are synced: pick a window when
/// nothing is selected, scroll the selection into view, and settle the strip on its resting places
/// (`NiriLayoutHandler.resolveSelection` runs these between every two pointer moves of a drag as well).
///
/// Two things hold the strip still: an edge being dragged (a window's or the desktop tile's frame), during which only
/// the drag itself moves the strip, and the empty desktop tile as the active column with nothing selected, which is a
/// resting place of its own and never falls back to another window.
extension NiriLayoutEngine {
    /// Which of the idle passes the relayout's own state allows.
    struct IdleViewportPass {
        /// The selection may be scrolled into view: the strip is idle, on the active screen, and no removal already
        /// corrected the view.
        var scrollsSelection: Bool
        /// The strip may be settled on its resting places: nothing excluded from the projection and no column
        /// removed before the active one.
        var settles: Bool
    }

    /// Whether the idle passes leave the strip of `workspaceId` exactly where it is: an edge is being dragged there.
    func holdsViewportForResize(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        interactiveResize?.workspaceId == workspaceId
    }

    /// Whether the strip rests on the empty desktop tile with no window selected (a click on it, a press on its edge,
    /// a swipe settling on it, Overview closing on it).
    func restsOnEmptyDesktopTile(state: ViewportState, in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard state.selectedNodeId == nil else { return false }
        let columns = columns(in: workspaceId)
        guard columns.indices.contains(state.activeColumnIndex) else { return false }
        let active = columns[state.activeColumnIndex]
        return active.isDesktopTile && active.windowNodes.isEmpty
    }

    /// The window an idle relayout selects when none is: the focused one when it is shown, else the first shown.
    /// None while the strip rests on the empty tile or an edge is dragged.
    func idleFallbackSelection(
        state: ViewportState,
        shownTokens: [WindowToken],
        preferredFocusToken: WindowToken?,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NodeId? {
        guard state.selectedNodeId == nil,
              !restsOnEmptyDesktopTile(state: state, in: workspaceId),
              !holdsViewportForResize(in: workspaceId)
        else { return nil }
        let token = preferredFocusToken.flatMap { shownTokens.contains($0) ? $0 : nil } ?? shownTokens.first
        return token.flatMap { findNode(for: $0, in: workspaceId)?.id }
    }

    /// Scrolls the selection into view and settles the strip, as far as `pass` allows; nothing at all while an edge is
    /// dragged. Returns whether the selection scroll and the settle moved the strip.
    func reconcileIdleViewport(
        _ pass: IdleViewportPass,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> (scrolled: Bool, settled: Bool) {
        assertSanctionedMutation()
        guard !holdsViewportForResize(in: context.workspaceId) else { return (false, false) }
        var scrolled = false
        if pass.scrollsSelection,
           let selectedId = state.selectedNodeId,
           let selected = findNode(by: selectedId, in: context.workspaceId)
        {
            scrolled = scrollSelectionIntoView(selected, context: context, state: &state)
        }
        let settled = pass.settles && correctViewportAfterColumnRemoval(context: context, state: &state)
        return (scrolled, settled)
    }

    private func scrollSelectionIntoView(
        _ selected: NiriNode,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        let offsetBefore = state.viewOffset
        let rebaseDeltaBefore = state.offsetTransition.rebaseDelta
        ensureSelectionVisible(node: selected, context: context, state: &state)
        let liveOffsetDelta = state.hasPendingOffsetAnimation
            ? state.offsetTransition.rebaseDelta - rebaseDeltaBefore
            : state.viewOffset - offsetBefore
        guard abs(liveOffsetDelta) > 1 else { return false }
        MouseTrace.record(
            "niri selection scroll ws=\(context.workspaceId) delta=\(Int(liveOffsetDelta)) active=\(state.activeColumnIndex)"
        )
        return true
    }
}
