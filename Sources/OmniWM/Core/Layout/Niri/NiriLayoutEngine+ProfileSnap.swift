// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    /// After the screen's divisions change, moves every column whose width is no longer offered onto
    /// the nearest width that is. Full-width columns stay full width.
    @discardableResult
    func snapColumnsToProfileWidths(context: NiriInteractionContext, state: inout ViewportState) -> Bool {
        assertSanctionedMutation()
        guard context.orientation == .horizontal else { return false }
        let profile = screenProfile(in: context.workspaceId)
        let geometry = context.sizingGeometry
        var changed = false
        for column in columns(in: context.workspaceId) where !column.isFullWidth {
            let share: Double = switch column.width {
            case let .proportion(proportion): Double(proportion)
            case let .fixed(pixels): Double(ProportionalSize.share(
                    ofSpan: pixels, availableSpace: geometry.primarySpan, gaps: geometry.gaps
                ))
            }
            if case .proportion = column.width, profile.index(of: share) != nil { continue }
            let target = profile.nearestWidth(to: share)
            let keepsSingleWindowOverride = column.hasManualSingleWindowWidthOverride
            applyColumnWidth(
                column,
                width: .proportion(CGFloat(target.value)),
                presetIndex: profile.widths.firstIndex(of: target),
                context: context,
                state: &state
            )
            column.hasManualSingleWindowWidthOverride = keepsSingleWindowOverride
            changed = true
        }
        return changed
    }
}
