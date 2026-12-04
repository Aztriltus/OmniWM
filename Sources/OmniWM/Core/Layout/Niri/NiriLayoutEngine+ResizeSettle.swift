// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    /// Ends the drag resize in progress on one of the screen's widths. Call it before the resize is cleared.
    func settleInteractiveResizeOnScreenWidth(context: NiriInteractionContext, state: inout ViewportState) {
        assertSanctionedMutation()
        guard let resize = interactiveResize,
              resize.originalContainerSpan != nil,
              resize.workspaceId == context.workspaceId,
              resize.orientation == context.orientation,
              let window = findNode(by: resize.windowId, in: resize.workspaceId) as? NiriWindow,
              let column = findColumn(containing: window, in: resize.workspaceId)
        else { return }
        // A leading-edge drag keeps the trailing edge still, so the settle must too.
        settleColumnOnScreenWidth(
            column,
            keepingTrailingEdge: resize.originalViewOffset != nil,
            context: context,
            state: &state
        )
    }

    /// Animates the column from where the pointer left it to the nearest of the screen's widths that
    /// its windows can take: past a window's minimum, and not past a window's maximum.
    func settleColumnOnScreenWidth(
        _ column: NiriContainer,
        keepingTrailingEdge: Bool,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        let horizontal = context.orientation == .horizontal
        guard !(horizontal ? column.isFullWidth : column.isFullHeight) else { return }
        let current = horizontal ? column.cachedWidth : column.cachedHeight
        guard current > 0 else { return }
        let geometry = context.sizingGeometry
        // The desktop tile settles on a width its floating windows fit in at their minimum widths.
        let bounds = horizontal && column.isDesktopTile
            ? (min: desktopTileMinimumWidth(column), max: nil)
            : horizontal
            ? projectedWidthBounds(for: column, workspaceId: context.workspaceId)
            : projectedHeightBounds(for: column, workspaceId: context.workspaceId)
        func share(_ span: CGFloat) -> Double {
            Double(ProportionalSize.share(ofSpan: span, availableSpace: geometry.primarySpan, gaps: geometry.gaps))
        }
        let profile = screenProfile(in: context.workspaceId)
        let target = profile.settledWidth(
            forShare: share(current), minimumShare: share(bounds.min), maximumShare: bounds.max.map(share)
        )
        let spec = ProportionalSize.proportion(CGFloat(target.value))
        let targetSpan = column.resolvedPrimarySpan(
            spec,
            orientation: context.orientation,
            availableSpace: geometry.primarySpan,
            gaps: geometry.gaps,
            contentInset: horizontal ? tabContentInset(for: column) : 0
        )
        let config = context.motion.scaled(windowMovementAnimationConfig)
        let refreshRate = displayRefreshRate(in: context.workspaceId)
        if horizontal {
            column.width = spec
            column.presetWidthIdx = profile.widths.firstIndex(of: target)
            column.animateWidthTo(
                newWidth: targetSpan,
                clock: animationClock,
                config: config,
                displayRefreshRate: refreshRate,
                animated: context.motion.animationsEnabled
            )
        } else {
            column.height = spec
            column.animateHeightTo(
                newHeight: targetSpan,
                clock: animationClock,
                config: config,
                displayRefreshRate: refreshRate,
                animated: context.motion.animationsEnabled
            )
        }
        let growth = targetSpan - current
        if keepingTrailingEdge, abs(growth) > 0.5 {
            state.animateToOffset(
                state.viewOffset + growth,
                motion: context.motion,
                config: windowMovementAnimationConfig,
                scale: displayScale(in: context.workspaceId)
            )
        }
    }

    /// Widths are shares of the screen, never pixels. Anything that still arrives in pixels
    /// (an older saved layout, a pixel-valued command) becomes the share it shows on this screen.
    func storePrimarySpansAsShares(in workspaceId: WorkspaceDescriptor.ID, geometry: NiriSizingGeometry) {
        func share(_ spec: ProportionalSize) -> ProportionalSize {
            guard case let .fixed(pixels) = spec else { return spec }
            return geometry.proportion(ofPrimarySpan: pixels)
        }
        for column in columns(in: workspaceId) where !column.isLiveHomeSpot && !column.isLiveDropSpace {
            switch geometry.orientation {
            case .horizontal:
                guard column.width.isFixed || column.savedWidth?.isFixed == true else { continue }
                column.width = share(column.width)
                column.savedWidth = column.savedWidth.map(share)
            case .vertical:
                guard column.height.isFixed || column.savedHeight?.isFixed == true else { continue }
                column.height = share(column.height)
                column.savedHeight = column.savedHeight.map(share)
            }
        }
    }
}
