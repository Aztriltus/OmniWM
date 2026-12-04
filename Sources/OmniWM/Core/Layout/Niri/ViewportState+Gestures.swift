// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension StripRest.Strip {
    /// The strip as the viewport sees it: column positions from `sizeKeyPath`, the working area's width, and the one
    /// place a fullscreen or maximised column has.
    init(
        containers: [NiriContainer],
        areas: ViewportFittingAreas,
        gap: CGFloat,
        sizeKeyPath: KeyPath<NiriContainer, CGFloat>
    ) {
        var position: CGFloat = 0
        var columns: [StripRest.Column] = []
        columns.reserveCapacity(containers.count)
        for (index, container) in containers.enumerated() {
            let span = container[keyPath: sizeKeyPath]
            let mode = container.effectiveSizingMode
            let fixedStart: CGFloat? = mode == .normal ? nil : position + areas.fitOffset(
                currentViewStart: position,
                target: ViewportColumnTarget(
                    index: index, position: position, span: span, mode: mode, columnCount: containers.count
                ),
                gap: gap
            )
            columns.append(StripRest.Column(position: position, span: span, fixedStart: fixedStart))
            position += span + gap
        }
        self.init(columns: columns, viewSpan: areas.span(of: areas.working), gap: gap)
    }
}

extension ViewportState {
    /// Settles a released three-finger swipe. A flick moves exactly one column from the active one and rests it flush
    /// left; anything else settles on the resting place nearest to where the strip is now. The chosen column becomes
    /// the active one and the strip springs there carrying the release's speed (or jumps, with animations off).
    mutating func endGesture(
        currentOffset: Double,
        release: StripRest.Release,
        columns: [NiriContainer],
        geometry: NiriViewportGeometry,
        motion: MotionSnapshot
    ) {
        guard !columns.isEmpty else {
            endGestureWithoutSnap(currentOffset: currentOffset)
            return
        }
        let sizeKeyPath = geometry.orientation.renderedSpanKeyPath
        let strip = StripRest.Strip(
            containers: columns,
            areas: ViewportFittingAreas(geometry: geometry),
            gap: geometry.gap,
            sizeKeyPath: sizeKeyPath
        )
        activeColumnIndex = activeColumnIndex.clamped(to: 0 ... columns.count - 1)
        let activePosition = strip.columns[activeColumnIndex].position
        guard let place = StripRest.releaseTarget(
            release,
            at: activePosition + CGFloat(currentOffset),
            active: activeColumnIndex,
            restingStart: activePosition + viewOffset,
            in: strip
        ) else {
            endGestureWithoutSnap(currentOffset: currentOffset)
            return
        }

        let newPosition = strip.columns[place.column].position
        if place.column != activeColumnIndex {
            viewOffsetToRestore = nil
        }
        activeColumnIndex = place.column
        activatePrevColumnOnRemoval = nil
        let targetOffset = place.viewStart - newPosition
        if motion.animationsEnabled {
            rebaseOffset(by: activePosition - newPosition)
            springOffset(to: targetOffset, config: motion.scaled(.niriHorizontalViewMovement))
        } else {
            jumpOffset(to: targetOffset)
        }
        noteRest(place.kind)
    }

    private mutating func endGestureWithoutSnap(currentOffset: Double) {
        jumpOffset(to: CGFloat(currentOffset))
        activatePrevColumnOnRemoval = nil
        viewOffsetToRestore = nil
    }
}
