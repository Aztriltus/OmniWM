// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
import QuartzCore

extension NiriLayoutEngine {
    /// The idle relayout's correction: a strip resting at one of the active column's places stays; one holding a
    /// kind of place follows that place when widths change; a free strip beyond the limits is brought back inside and
    /// the active column shown with the minimal-scroll rule.
    func correctViewportAfterColumnRemoval(
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        let cols = columns(in: context.workspaceId)
        guard !cols.isEmpty else { return false }

        let viewFrame = monitorForWorkspace(context.workspaceId)?.frame
        resolvePrimaryContainerSpans(
            in: context.workspaceId,
            workingFrame: context.workingFrame, gaps: context.gaps,
            orientation: context.orientation, motion: context.motion
        )
        let activeIdx = state.activeColumnIndex.clamped(to: 0 ... (cols.count - 1))
        state.activeColumnIndex = activeIdx
        let scale = displayScale(in: context.workspaceId)
        let strip = ViewportState.restStrip(cols, context: context, scale: scale, viewFrame: viewFrame)
        let activePosition = strip.columns[activeIdx].position
        let held = state.heldRest
        let offset: CGFloat
        switch StripRest.settle(
            viewStart: activePosition + state.viewOffset, active: activeIdx, held: held, in: strip
        ) {
        case .stay:
            return false
        case let .rest(at: start):
            offset = start - activePosition
        case let .clamp(to: start):
            offset = state.computeVisibleOffset(
                containerIndex: activeIdx, containers: cols, context: context, currentViewStart: start,
                scale: scale, viewFrame: viewFrame
            )
            guard abs(offset - state.viewOffset) > StripRest.restTolerance else { return false }
        }
        state.animateToOffset(offset, motion: context.motion, scale: scale)
        state.noteRest(held == .free
            ? StripRest.kind(at: activePosition + offset, of: activeIdx, in: strip)
            : held)
        return true
    }
}
