// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriFullSpanViewportRestore {
    let columnId: NodeId
    let orientation: Monitor.Orientation
    let offset: CGFloat
}

extension NiriLayoutEngine {
    func prepareFullSpanViewportRestore(
        for column: NiriContainer, context: NiriInteractionContext, state: borrowing ViewportState
    ) -> NiriFullSpanViewportRestore? {
        guard let workspace = states[context.workspaceId] else { return nil }
        let columns = workspace.root.columns
        let activeIndex = state.activeColumnIndex
        let selection = state.selectedNodeId
        let isAnchor = columns.count > 1 && columns.indices.contains(activeIndex)
            && columns[activeIndex] === column
            && (selection == nil || column.windowNodes.contains { $0.id == selection })
        let isFullSpan = context.orientation == .horizontal ? column.isFullWidth : column.isFullHeight
        if isFullSpan {
            guard let restore = workspace.fullSpanViewportRestore, restore.columnId == column.id,
                  restore.orientation == context.orientation
            else { return nil }
            workspace.fullSpanViewportRestore = nil
            fullSpanViewportRestoreCount -= 1
            return isAnchor ? restore : nil
        }
        if isAnchor {
            if workspace.fullSpanViewportRestore == nil { fullSpanViewportRestoreCount += 1 }
            workspace.fullSpanViewportRestore = NiriFullSpanViewportRestore(
                columnId: column.id, orientation: context.orientation, offset: state.viewOffset
            )
        }
        return nil
    }

    func discardFullSpanViewportRestore(in workspaceId: WorkspaceDescriptor.ID) {
        guard fullSpanViewportRestoreCount > 0, let workspace = states[workspaceId],
              workspace.fullSpanViewportRestore != nil
        else { return }
        workspace.fullSpanViewportRestore = nil
        fullSpanViewportRestoreCount -= 1
    }

    func restoreFullSpanViewport(
        _ restore: NiriFullSpanViewportRestore, for column: NiriContainer,
        context: NiriInteractionContext, state: inout ViewportState
    ) -> Bool {
        let scale = displayScale(in: context.workspaceId)
        let viewFrame = monitorForWorkspace(context.workspaceId)?.frame
        return withProjectedViewport(state: &state, context: context) { columns, projected in
            let activeIndex = projected.activeColumnIndex
            guard columns.indices.contains(activeIndex), columns[activeIndex] === column else { return false }
            let span = context.orientation.settledSpanKeyPath
            let position = projected.containerPosition(
                at: activeIndex, containers: columns, gap: context.gaps, sizeKeyPath: span
            )
            let strip = ViewportState.restStrip(columns, context: context, scale: scale, viewFrame: viewFrame)
            var start = position + restore.offset
            if StripRest.kind(at: start, of: activeIndex, in: strip) == .free, let limits = StripRest.limits(of: strip) {
                start = start.clamped(to: limits)
            }
            let target = projected.computeVisibleOffset(
                containerIndex: activeIndex, containers: columns, context: context,
                currentViewStart: start, scale: scale, viewFrame: viewFrame
            )
            projected.animateToOffset(target, motion: context.motion, scale: scale)
            projected.noteRest(StripRest.kind(at: position + target, of: activeIndex, in: strip))
            return true
        } ?? false
    }
}
