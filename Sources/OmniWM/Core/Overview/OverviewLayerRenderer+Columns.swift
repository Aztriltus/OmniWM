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
        columnLayers[section.workspaceId] = retained
    }
}
