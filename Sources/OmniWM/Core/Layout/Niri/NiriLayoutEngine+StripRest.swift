// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    /// The range a swipe starting now may move the strip without resistance, as offsets from where it is: the
    /// resting limits, widened to take in where the strip already is. With the rubber band's reach.
    func gestureRestingRange(
        state: ViewportState,
        context: NiriInteractionContext,
        viewFrame: CGRect?,
        scale: CGFloat
    ) -> (range: ClosedRange<Double>, dimension: Double)? {
        assertSanctionedMutation()
        let projected = projectedColumns(in: context.workspaceId)
        guard !projected.isEmpty else { return nil }
        return withProjectedPrimarySpans(projected, context: context) {
            let strip = StripRest.Strip(
                containers: projected.map(\.column),
                areas: ViewportFittingAreas(geometry: NiriViewportGeometry(
                    gap: context.gaps,
                    viewportSpan: context.primarySpan,
                    orientation: context.orientation,
                    workingArea: context.workingFrame,
                    viewFrame: viewFrame,
                    scale: scale
                )),
                gap: context.gaps,
                sizeKeyPath: context.orientation.renderedSpanKeyPath
            )
            guard let limits = StripRest.limits(of: strip) else { return nil }
            let active = projectedActiveColumnIndex(state: state, columns: projected, in: context.workspaceId)
            let viewStart = strip.columns[active].position + state.viewOffset
            return (
                Double(min(limits.lowerBound - viewStart, 0)) ... Double(max(limits.upperBound - viewStart, 0)),
                Double(context.primarySpan * StripRest.rubberBandShare)
            )
        }
    }
}
