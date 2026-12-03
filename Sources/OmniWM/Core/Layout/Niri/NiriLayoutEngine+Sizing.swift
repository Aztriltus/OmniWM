// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension NiriLayoutEngine {
    private func cachedWidthForResizeStart(
        _ column: NiriContainer,
        in workspaceId: WorkspaceDescriptor.ID,
        workingFrame: CGRect,
        gaps: CGFloat
    ) -> CGFloat {
        if column.cachedWidth <= 0 {
            if let singleWindowContext = singleWindowLayoutContext(in: workspaceId),
               singleWindowContext.container === column
            {
                column.cachedWidth = resolvedSingleWindowRect(
                    for: singleWindowContext,
                    in: workingFrame,
                    scale: 1.0,
                    gaps: .init(horizontal: gaps, vertical: 0),
                    orientation: .horizontal
                ).width
            } else {
                column.resolveAndCacheWidth(
                    workingAreaWidth: workingFrame.width,
                    gaps: gaps,
                    contentInset: tabContentInset(for: column)
                )
            }
        }

        return column.cachedWidth
    }

    func tabContentInset(for column: NiriContainer) -> CGFloat {
        column.isTabbed ? renderStyle.tabIndicatorWidth : 0
    }

    func isViewportAnchor(
        _ column: NiriContainer,
        in workspaceId: WorkspaceDescriptor.ID,
        state: ViewportState
    ) -> Bool {
        if let selectedId = state.selectedNodeId,
           column.windowNodes.contains(where: { $0.id == selectedId })
        {
            return true
        }
        return columnIndex(of: column, in: workspaceId) == state.activeColumnIndex
    }

    func applyColumnWidth(
        _ column: NiriContainer,
        width newWidth: ProportionalSize,
        presetIndex: Int?,
        context: NiriInteractionContext,
        state: inout ViewportState,
        recoversSettledCoverage: Bool = true
    ) {
        cancelInteractiveResize(for: column, in: context.workspaceId)

        column.width = newWidth
        column.presetWidthIdx = presetIndex
        column.isFullWidth = false
        column.savedWidth = nil
        column.hasManualSingleWindowWidthOverride = true

        let targetPixels = column.resolvedWidthPixels(
            newWidth,
            availableSpan: context.workingFrame.width,
            gaps: context.gaps,
            contentInset: tabContentInset(for: column)
        )

        column.animateWidthTo(
            newWidth: targetPixels,
            clock: animationClock,
            config: context.motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: context.workspaceId),
            animated: context.motion.animationsEnabled
        )

        guard isViewportAnchor(column, in: context.workspaceId, state: state) else { return }
        if context.orientation == .horizontal {
            ensureContainerSelectionVisible(column, context: context, state: &state)
        }
        if recoversSettledCoverage {
            recoverSettledCoverage(
                context: context,
                state: &state
            )
        }
    }

    private func ensureContainerSelectionVisible(
        _ column: NiriContainer,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        guard let window = column.activeWindow ?? column.windowNodes.first else { return }
        ensureSelectionVisible(node: window, context: context, state: &state)
    }

    private func applyContainerHeight(
        _ column: NiriContainer,
        height newHeight: ProportionalSize,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        cancelInteractiveResize(for: column, in: context.workspaceId)

        column.height = newHeight
        column.isFullHeight = false
        column.savedHeight = nil
        column.hasManualSingleWindowHeightOverride = true
        column.animateHeightTo(
            newHeight: column.resolvedHeightPixels(
                newHeight,
                availableSpan: context.workingFrame.height,
                gaps: context.gaps
            ),
            clock: animationClock,
            config: context.motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: context.workspaceId),
            animated: context.motion.animationsEnabled
        )

        let verticalContext = context.oriented(.vertical)
        guard isViewportAnchor(column, in: context.workspaceId, state: state) else { return }
        ensureContainerSelectionVisible(column, context: verticalContext, state: &state)
        recoverSettledCoverage(context: verticalContext, state: &state)
    }

    private func toggleContainerHeight(
        _ column: NiriContainer,
        forwards: Bool,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        let currentHeight = column.currentHeightForSizing(
            workingAreaHeight: context.workingFrame.height,
            gaps: context.gaps
        )
        let presets = presetContainerPrimarySpans(in: context.workspaceId)
        let nextIndex = column.nextHeightPresetIndex(
            forwards: forwards,
            currentHeight: currentHeight,
            presets: presets,
            availableSpan: context.workingFrame.height,
            gaps: context.gaps
        )

        let newHeight = presets[nextIndex].asProportionalSize
        applyContainerHeight(
            column,
            height: newHeight,
            context: context,
            state: &state
        )
    }

    private func toggleFullHeight(
        _ column: NiriContainer,
        context: NiriInteractionContext,
        state: inout ViewportState,
        restore: NiriFullSpanViewportRestore?
    ) {
        resolvePrimaryContainerSpans(
            in: context.workspaceId,
            workingFrame: context.workingFrame,
            gaps: context.gaps,
            orientation: .vertical
        )
        let containers = columns(in: context.workspaceId)
        let activeIndex = state.activeColumnIndex.clamped(to: 0 ... max(0, containers.count - 1))
        func activePosition(in viewport: borrowing ViewportState) -> CGFloat {
            viewport.containerPosition(
                at: activeIndex, containers: containers, gap: context.gaps, sizeKeyPath: \.settledHeight
            )
        }
        let previousActivePosition = activePosition(in: state)
        let previousHeight = column.currentHeightForSizing(
            workingAreaHeight: context.workingFrame.height,
            gaps: context.gaps
        )
        cancelInteractiveResize(for: column, in: context.workspaceId)
        let effectiveHeight = column.toggleFullHeightSpec()
        let newHeight = column.resolvedHeightPixels(
            effectiveHeight,
            availableSpan: context.workingFrame.height,
            gaps: context.gaps
        )

        guard abs(newHeight - previousHeight) > 0.001 else { return }
        column.animateHeightTo(
            newHeight: newHeight,
            clock: animationClock,
            config: context.motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: context.workspaceId),
            animated: context.motion.animationsEnabled
        )

        guard isViewportAnchor(column, in: context.workspaceId, state: state) else { return }
        if let restore, restoreFullSpanViewport(restore, for: column, context: context, state: &state) {
            return
        }
        let settings = effectiveSettings(in: context.workspaceId)
        if settings.centerFocusedColumn == .always
            || (settings.alwaysCenterSingleColumn && containers.count == 1)
        {
            ensureContainerSelectionVisible(column, context: context, state: &state)
        } else {
            let currentActivePosition = activePosition(in: state)
            state.rebaseOffset(by: previousActivePosition - currentActivePosition)
        }
        recoverSettledCoverage(context: context, state: &state)
    }

    func toggleContainerPrimarySpan(
        _ column: NiriContainer,
        forwards: Bool,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        assertSanctionedMutation()
        let presets = presetContainerPrimarySpans(in: context.workspaceId)
        guard !presets.isEmpty else { return }
        beginManualPrimarySpanResize(column, in: context.workspaceId, geometry: context.sizingGeometry)
        if context.orientation == .vertical {
            toggleContainerHeight(
                column,
                forwards: forwards,
                context: context,
                state: &state
            )
            return
        }

        let previousWidth = cachedWidthForResizeStart(
            column,
            in: context.workspaceId,
            workingFrame: context.workingFrame,
            gaps: context.gaps
        )

        let nextIdx = nextContainerWidthPresetIndex(
            column,
            presets: presets,
            currentPixels: previousWidth,
            forwards: forwards,
            context: context
        )

        let newWidth = presets[nextIdx].asProportionalSize

        applyColumnWidth(
            column,
            width: newWidth,
            presetIndex: nextIdx,
            context: context,
            state: &state
        )
    }

    func setContainerPrimarySpan(
        _ column: NiriContainer,
        to span: ProportionalSize,
        presetIndex: Int?,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        assertSanctionedMutation()
        beginManualPrimarySpanResize(column, in: context.workspaceId, geometry: context.sizingGeometry)
        switch context.orientation {
        case .horizontal:
            applyColumnWidth(column, width: span, presetIndex: presetIndex, context: context, state: &state)
        case .vertical:
            applyContainerHeight(column, height: span, context: context, state: &state)
        }
    }

    private func nextContainerWidthPresetIndex(
        _ column: NiriContainer,
        presets: [PresetSize],
        currentPixels: CGFloat,
        forwards: Bool,
        context: NiriInteractionContext
    ) -> Int {
        let presetCount = presets.count

        let nextIdx: Int
        if !column.isFullWidth, let currentIdx = column.presetWidthIdx, currentIdx < presetCount {
            if forwards {
                nextIdx = (currentIdx + 1) % presetCount
            } else {
                nextIdx = (currentIdx - 1 + presetCount) % presetCount
            }
        } else {
            let currentTile: CGFloat
            if let singleWindowContext = singleWindowLayoutContext(in: context.workspaceId),
               singleWindowContext.container === column,
               !column.hasManualSingleWindowWidthOverride
            {
                currentTile = column.resolvedWidthPixels(
                    column.width,
                    availableSpan: context.workingFrame.width,
                    gaps: context.gaps,
                    contentInset: tabContentInset(for: column)
                )
            } else {
                currentTile = currentPixels
            }

            if forwards {
                nextIdx = presets.firstIndex { preset in
                    currentTile + 1 < column.resolvedWidthPixels(
                        preset.asProportionalSize,
                        availableSpan: context.workingFrame.width,
                        gaps: context.gaps,
                        contentInset: tabContentInset(for: column)
                    )
                } ?? 0
            } else {
                let matchingIndex = presets.lastIndex { preset in
                    column.resolvedWidthPixels(
                        preset.asProportionalSize,
                        availableSpan: context.workingFrame.width,
                        gaps: context.gaps,
                        contentInset: tabContentInset(for: column)
                    ) + 1 < currentTile
                }
                nextIdx = matchingIndex ?? (presetCount - 1)
            }
        }
        return nextIdx
    }

    func setContainerPrimarySpan(
        _ column: NiriContainer,
        change: NiriSizeChange,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        assertSanctionedMutation()
        beginManualPrimarySpanResize(column, in: context.workspaceId, geometry: context.sizingGeometry)
        let horizontal = context.orientation == .horizontal
        let currentSpec = horizontal
            ? (column.isFullWidth ? .proportion(1) : column.width)
            : (column.isFullHeight ? .proportion(1) : column.height)
        let axisSpan = horizontal ? context.workingFrame.width : context.workingFrame.height
        let contentInset = horizontal ? tabContentInset(for: column) : 0
        let currentPixels: CGFloat
        if case .adjustProportion = change, currentSpec.isProportion {
            currentPixels = column.resolvedPrimarySpan(
                currentSpec,
                orientation: context.orientation,
                availableSpace: axisSpan,
                gaps: context.gaps,
                contentInset: contentInset,
                applyingPackingHints: false
            )
        } else if horizontal {
            currentPixels = column.resolvedWidthPixels(
                currentSpec,
                availableSpan: axisSpan,
                gaps: context.gaps,
                contentInset: contentInset
            )
        } else {
            currentPixels = column.currentHeightForSizing(workingAreaHeight: axisSpan, gaps: context.gaps)
        }
        var newSpan = change.primarySpanSpec(
            currentPixels: currentPixels,
            axisSpan: axisSpan,
            gaps: context.gaps
        )
        if case let .fixed(pixels) = newSpan {
            newSpan = context.sizingGeometry.proportion(ofPrimarySpan: pixels)
        }
        if horizontal {
            applyColumnWidth(column, width: newSpan, presetIndex: nil, context: context, state: &state)
        } else {
            applyContainerHeight(column, height: newSpan, context: context, state: &state)
        }
    }

    /// Steps the column to the next wider or narrower width of its screen; at either end it stays put.
    @discardableResult
    func stepContainerPrimarySpan(
        _ column: NiriContainer,
        wider: Bool,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        let horizontal = context.orientation == .horizontal
        let geometry = context.sizingGeometry
        let isFull = horizontal ? column.isFullWidth : column.isFullHeight
        let spec: ProportionalSize = isFull ? .proportion(1) : (horizontal ? column.width : column.height)
        let share: CGFloat = switch spec {
        case let .proportion(proportion): proportion
        case let .fixed(pixels): ProportionalSize.share(
                ofSpan: pixels, availableSpace: geometry.primarySpan, gaps: geometry.gaps
            )
        }
        let profile = screenProfile(in: context.workspaceId)
        guard let target = wider ? profile.nextWider(than: Double(share)) : profile.nextNarrower(than: Double(share))
        else { return false }
        beginManualPrimarySpanResize(column, in: context.workspaceId, geometry: geometry)
        let span = ProportionalSize.proportion(CGFloat(target.value))
        if horizontal {
            applyColumnWidth(
                column, width: span, presetIndex: profile.widths.firstIndex(of: target), context: context, state: &state
            )
        } else {
            applyContainerHeight(column, height: span, context: context, state: &state)
        }
        return true
    }

    func toggleContainerFullPrimarySpan(
        _ column: NiriContainer,
        context: NiriInteractionContext,
        state: inout ViewportState,
        restoresViewport: Bool = true
    ) {
        assertSanctionedMutation()
        beginManualPrimarySpanResize(column, in: context.workspaceId, geometry: context.sizingGeometry)
        if !restoresViewport { discardFullSpanViewportRestore(in: context.workspaceId) }
        let restore = restoresViewport ? prepareFullSpanViewportRestore(for: column, context: context, state: state) :
            nil
        if context.orientation == .vertical {
            toggleFullHeight(
                column,
                context: context,
                state: &state,
                restore: restore
            )
            return
        }

        cancelInteractiveResize(for: column, in: context.workspaceId)
        let targetSpec = column.toggleFullWidthSpec()
        let targetPixels = column.resolvedWidthPixels(
            targetSpec,
            availableSpan: context.workingFrame.width,
            gaps: context.gaps,
            contentInset: tabContentInset(for: column)
        )

        column.animateWidthTo(
            newWidth: targetPixels,
            clock: animationClock,
            config: context.motion.scaled(windowMovementAnimationConfig),
            displayRefreshRate: displayRefreshRate(in: context.workspaceId),
            animated: context.motion.animationsEnabled
        )

        guard isViewportAnchor(column, in: context.workspaceId, state: state) else { return }
        if let restore,
           restoreFullSpanViewport(restore, for: column, context: context, state: &state)
        {
            return
        }
        ensureContainerSelectionVisible(column, context: context, state: &state)
        recoverSettledCoverage(
            context: context,
            state: &state
        )
    }
}
