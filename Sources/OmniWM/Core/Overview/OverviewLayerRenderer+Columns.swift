// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

extension OverviewLayerRenderer {
    /// Columns are their cards; only the desktop tile is drawn, as a faint outlined region its floating windows sit in.
    func addColumnChrome(
        _ section: OverviewWorkspaceSection,
        layout: OverviewLayout,
        to sectionLayer: CALayer
    ) {
        var retained: [Int: CALayer] = [:]
        for column in layout.niriColumnsByWorkspace[section.workspaceId] ?? [] where column.isDesktopTile {
            let layer = columnLayers[section.workspaceId]?[column.columnIndex] ?? CALayer()
            layer.frame = column.frame
            layer.backgroundColor = Colors.desktopTileFill
            layer.borderColor = Colors.desktopTileBorder
            layer.borderWidth = 1
            layer.cornerRadius = Metrics.columnCornerRadius
            sectionLayer.addSublayer(layer)
            retained[column.columnIndex] = layer
        }
        if let slot = layout.dragSlot, slot.workspaceId == section.workspaceId {
            // The reserved slot: where the dragged window will land. Kept with the column layers, so it slides with
            // the reflow like the cards making room around it.
            let layer = columnLayers[section.workspaceId]?[Self.dragSlotKey] ?? CALayer()
            let accent = OverviewRenderPalette.accentColor()
            layer.frame = slot.frame
            layer.backgroundColor = accent.copy(alpha: Self.dragSlotFillAlpha)
            layer.borderColor = accent.copy(alpha: Self.dragSlotBorderAlpha)
            layer.borderWidth = 1
            layer.cornerRadius = Metrics.windowCornerRadius
            sectionLayer.addSublayer(layer)
            retained[Self.dragSlotKey] = layer
        }
        columnLayers[section.workspaceId] = retained
    }

    /// The slot's key among a section's column layers; no column has a negative index.
    static let dragSlotKey = -1
    static let dragSlotFillAlpha: CGFloat = 0.08
    static let dragSlotBorderAlpha: CGFloat = 0.45
}
