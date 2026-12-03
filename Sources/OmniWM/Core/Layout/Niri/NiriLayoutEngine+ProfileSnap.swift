// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    /// After the screen's divisions change, moves every column whose width is no longer offered onto
    /// the nearest width that is. Full-width columns stay full width; the width they return to is settled too.
    @discardableResult
    func snapColumnsToProfileWidths(context: NiriInteractionContext, state: inout ViewportState) -> Bool {
        assertSanctionedMutation()
        guard context.orientation == .horizontal else { return false }
        let profile = screenProfile(in: context.workspaceId)
        let geometry = context.sizingGeometry
        var changed = false
        func offered(_ spec: ProportionalSize) -> ProportionalSize? {
            let share: Double = switch spec {
            case let .proportion(proportion): Double(proportion)
            case let .fixed(pixels): Double(ProportionalSize.share(
                    ofSpan: pixels, availableSpace: geometry.primarySpan, gaps: geometry.gaps
                ))
            }
            if case .proportion = spec, profile.index(of: share) != nil { return nil }
            return .proportion(CGFloat(profile.nearestWidth(to: share).value))
        }
        for column in columns(in: context.workspaceId) where column.isFullWidth {
            // Full width stays; the width behind it (what turning it off returns to) must still be on offer.
            if let width = offered(column.width) {
                column.width = width
                changed = true
            }
            if let saved = column.savedWidth, let width = offered(saved) {
                column.savedWidth = width
                changed = true
            }
        }
        for column in columns(in: context.workspaceId) where !column.isFullWidth {
            guard case let .proportion(snapped) = offered(column.width) else { continue }
            let target = profile.nearestWidth(to: Double(snapped))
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

    /// The widths each strip's screen offers right now.
    func offeredWidthsByWorkspace() -> [WorkspaceDescriptor.ID: [ScreenFraction]] {
        Dictionary(uniqueKeysWithValues: workspaceIds().map { ($0, screenProfile(in: $0).widths) })
    }

    /// Forgets undo and redo for every strip whose offered widths differ from `before`: its steps hold widths that
    /// can no longer be reached. A change of opening width alone keeps them.
    @discardableResult
    func clearLayoutHistoryWhereWidthsChanged(from before: [WorkspaceDescriptor.ID: [ScreenFraction]]) -> Bool {
        assertSanctionedMutation()
        var cleared = false
        for workspaceId in workspaceIds() where before[workspaceId] != screenProfile(in: workspaceId).widths {
            clearLayoutHistory(in: workspaceId)
            cleared = true
        }
        return cleared
    }
}
