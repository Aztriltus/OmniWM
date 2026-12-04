// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension ViewportState {
    mutating func transitionToColumn(
        _ newIndex: Int,
        columns: [NiriContainer],
        context: NiriInteractionContext,
        animate: Bool,
        scale: CGFloat = 2.0,
        viewFrame: CGRect? = nil
    ) {
        guard !columns.isEmpty else { return }
        let clampedIndex = newIndex.clamped(to: 0 ... (columns.count - 1))

        let oldActivePosition = containerPosition(
            at: activeColumnIndex,
            containers: columns,
            gap: context.gaps,
            sizeKeyPath: context.orientation.renderedSpanKeyPath
        )

        activeColumnIndex = clampedIndex

        let newActivePosition = containerPosition(
            at: clampedIndex,
            containers: columns,
            gap: context.gaps,
            sizeKeyPath: context.orientation.renderedSpanKeyPath
        )
        let offsetDelta = oldActivePosition - newActivePosition

        rebaseOffset(by: offsetDelta)

        let settledActivePosition = containerPosition(
            at: clampedIndex,
            containers: columns,
            gap: context.gaps,
            sizeKeyPath: context.orientation.settledSpanKeyPath
        )
        let targetOffset = computeVisibleOffset(
            containerIndex: clampedIndex,
            containers: columns,
            context: context,
            currentViewStart: settledActivePosition + viewOffset,
            scale: scale,
            viewFrame: viewFrame
        )

        applyColumnTransition(targetOffset: targetOffset, motion: context.motion, animate: animate, scale: scale)
        noteRest(StripRest.kind(
            at: settledActivePosition + viewOffset,
            of: clampedIndex,
            in: Self.restStrip(columns, context: context, scale: scale, viewFrame: viewFrame)
        ))
    }

    private mutating func applyColumnTransition(
        targetOffset: CGFloat,
        motion: MotionSnapshot,
        animate: Bool,
        scale: CGFloat
    ) {
        let pixel: CGFloat = 1.0 / max(scale, 1.0)
        let toDiff = targetOffset - viewOffset
        if abs(toDiff) < pixel {
            rebaseOffset(by: toDiff)
            activatePrevColumnOnRemoval = nil
            viewOffsetToRestore = nil
            return
        }

        if animate {
            animateToOffset(targetOffset, motion: motion)
        } else {
            jumpOffset(to: targetOffset)
        }

        activatePrevColumnOnRemoval = nil
        viewOffsetToRestore = nil
    }

    /// Scrolls the strip so the container shows. With `.centre` the container goes to its centred place. With
    /// `.minimal` a resting place the strip holds for the container is kept (recomputed for its current width);
    /// otherwise the strip moves only as far as needed to show it, to the nearer flush place. The kind of place it
    /// ends at is recorded.
    mutating func ensureContainerVisible(
        containerIndex: Int,
        containers: [NiriContainer],
        context: NiriInteractionContext,
        animate: Bool = true,
        preference: StripRest.Preference = .minimal,
        animationConfig: SpringConfig? = nil,
        scale: CGFloat = 2.0,
        viewFrame: CGRect? = nil
    ) {
        guard !containers.isEmpty, containerIndex >= 0, containerIndex < containers.count else { return }

        let sizeKeyPath = context.orientation.settledSpanKeyPath
        let stationaryOffset = viewOffset
        let activePos = containerPosition(
            at: activeColumnIndex,
            containers: containers,
            gap: context.gaps,
            sizeKeyPath: sizeKeyPath
        )
        let stationaryViewStart = activePos + stationaryOffset
        let strip = Self.restStrip(containers, context: context, scale: scale, viewFrame: viewFrame)
        let targetPosition = strip.columns[containerIndex].position
        let held = containerIndex == activeColumnIndex ? heldRest : .free

        let targetStart: CGFloat
        if preference == .centre, let centred = StripRest.viewStart(.centred, of: containerIndex, in: strip) {
            targetStart = centred
        } else if let kept = StripRest.viewStart(held, of: containerIndex, in: strip) {
            targetStart = kept
        } else {
            targetStart = targetPosition + computeVisibleOffset(
                containerIndex: containerIndex,
                containers: containers,
                context: context,
                currentViewStart: stationaryViewStart,
                scale: scale,
                viewFrame: viewFrame
            )
        }

        guard let targetOffset = Self.visibilityCorrection(
            from: stationaryOffset, to: targetStart - targetPosition, scale: scale
        ) else {
            noteRest(StripRest.kind(at: targetPosition + viewOffset, of: containerIndex, in: strip))
            return
        }

        if animate {
            animateToOffset(
                targetOffset,
                motion: context.motion,
                config: animationConfig,
                scale: scale
            )
        } else {
            jumpOffset(to: targetOffset)
        }
        noteRest(StripRest.kind(at: targetStart, of: containerIndex, in: strip))
    }

    /// The strip's resting places as the settled layout will draw them.
    static func restStrip(
        _ containers: [NiriContainer],
        context: NiriInteractionContext,
        scale: CGFloat,
        viewFrame: CGRect?
    ) -> StripRest.Strip {
        StripRest.Strip(
            containers: containers,
            areas: ViewportFittingAreas(geometry: NiriViewportGeometry(
                gap: context.gaps,
                viewportSpan: context.primarySpan,
                orientation: context.orientation,
                workingArea: context.workingFrame,
                viewFrame: viewFrame,
                scale: scale
            )),
            gap: context.gaps,
            sizeKeyPath: context.orientation.settledSpanKeyPath
        )
    }
}

extension ViewportState {
    mutating func retargetColumn(
        to targetIndex: Int,
        columns: [NiriContainer],
        gap: CGFloat,
        orientation: Monitor.Orientation,
        previousPosition: CGFloat? = nil
    ) {
        let oldActivePosition = previousPosition
            ?? containerPosition(
                at: activeColumnIndex,
                containers: columns,
                gap: gap,
                sizeKeyPath: orientation.renderedSpanKeyPath
            )
        let newActivePosition = containerPosition(
            at: targetIndex,
            containers: columns,
            gap: gap,
            sizeKeyPath: orientation.renderedSpanKeyPath
        )
        rebaseOffset(by: oldActivePosition - newActivePosition)
        activeColumnIndex = targetIndex
        activatePrevColumnOnRemoval = nil
        viewOffsetToRestore = nil
    }
}
