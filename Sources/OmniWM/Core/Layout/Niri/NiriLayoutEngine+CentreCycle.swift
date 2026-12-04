// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct ColumnSpanBeforeFull: Equatable {
    let orientation: Monitor.Orientation
    let spec: ProportionalSize
    let presetIndex: Int?
    let hadManualSpan: Bool
    let centre: CGFloat?

    func restoreManualOverride(on column: NiriContainer) {
        if orientation == .horizontal {
            column.hasManualSingleWindowWidthOverride = hadManualSpan
        } else {
            column.hasManualSingleWindowHeightOverride = hadManualSpan
        }
    }
}

extension NiriLayoutEngine {
    @discardableResult
    func toggleColumnFullSpanAndBack(
        _ column: NiriContainer,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        let horizontal = context.orientation == .horizontal
        let spec = horizontal ? column.width : column.height
        let presetIndex = horizontal ? column.presetWidthIdx : nil
        let isFull = horizontal ? column.isFullWidth : column.isFullHeight
        let full = ProportionalSize.proportion(1)
        if let before = column.spanBeforeFull, before.orientation == context.orientation, spec == full,
           presetIndex == nil, !isFull
        {
            setContainerPrimarySpan(
                column,
                to: before.spec,
                presetIndex: before.presetIndex,
                context: context,
                state: &state
            )
            before.restoreManualOverride(on: column)
            if let centre = before.centre {
                centreColumn(column, on: centre, animated: true, context: context, state: &state)
            }
            return true
        }
        let settled = horizontal ? column.settledWidth : column.settledHeight
        let pixels = settled > 0 ? settled : spanPixels(
            spec,
            for: column,
            context: context
        )
        guard !isFull, spec != full,
              pixels < spanPixels(full, for: column, context: context) - 1
        else { return false }
        let centre = settledScreenSpan(of: column, context: context, state: state)
            .map { ($0.lowerBound + $0.upperBound) / 2 }
        let before = ColumnSpanBeforeFull(
            orientation: context.orientation,
            spec: spec,
            presetIndex: presetIndex,
            hadManualSpan: horizontal
                ? column.hasManualSingleWindowWidthOverride : column.hasManualSingleWindowHeightOverride,
            centre: centre
        )
        setContainerPrimarySpan(column, to: full, presetIndex: nil, context: context, state: &state)
        column.spanBeforeFull = before
        if let centre {
            centreColumn(column, on: centre, animated: true, context: context, state: &state)
        }
        return true
    }
}

extension NiriLayoutEngine {
    private func settledScreenSpan(
        of column: NiriContainer,
        context: NiriInteractionContext,
        state: ViewportState
    ) -> ClosedRange<CGFloat>? {
        let horizontal = context.orientation == .horizontal
        let cached = horizontal ? column.cachedWidth : column.cachedHeight
        if horizontal { column.cachedWidth = column.settledWidth } else { column.cachedHeight = column.settledHeight }
        defer {
            if horizontal { column.cachedWidth = cached } else { column.cachedHeight = cached }
        }
        return columnScreenSpan(column, context: context, state: state)
    }

    private func spanPixels(
        _ spec: ProportionalSize,
        for column: NiriContainer,
        context: NiriInteractionContext
    ) -> CGFloat {
        column.resolvedPrimarySpan(
            spec,
            orientation: context.orientation,
            availableSpace: context.primarySpan,
            gaps: context.gaps,
            contentInset: context.orientation == .horizontal ? tabContentInset(for: column) : 0
        )
    }
}
