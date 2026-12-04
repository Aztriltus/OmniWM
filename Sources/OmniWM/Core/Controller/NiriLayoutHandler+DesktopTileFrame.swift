// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutHandler {
    /// The desktop tile's frame on every display that shows a strip with one, hidden or not.
    func desiredDesktopTileFrames() -> [DesiredDesktopTileFrame] {
        guard let controller, let engine = controller.niriEngine else { return [] }
        var frames: [DesiredDesktopTileFrame] = []
        for monitor in controller.workspaceManager.monitors {
            guard let workspace = controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id),
                  let frame = desktopTileFrame(
                      engine: engine, workspaceId: workspace.id, monitorId: monitor.id, displayFrame: monitor.frame
                  )
            else { continue }
            frames.append(frame)
        }
        return frames
    }

    func desktopTileFrame(
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        monitor: LayoutMonitorSnapshot
    ) -> DesiredDesktopTileFrame? {
        desktopTileFrame(
            engine: engine, workspaceId: workspaceId, monitorId: monitor.monitorId, displayFrame: monitor.frame
        )
    }

    /// Where the frame goes this tick: the tile's rectangle as the strip has just laid it out, so it moves with the
    /// windows. Nil when the strip has no tile or the tile has no usable rectangle.
    private func desktopTileFrame(
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        monitorId: Monitor.ID,
        displayFrame: CGRect
    ) -> DesiredDesktopTileFrame? {
        guard let controller,
              let tile = engine.desktopTile(in: workspaceId),
              let rect = tile.renderedFrame ?? tile.frame,
              let frame = DesktopTileFrameGeometry.frameRect(tile: rect)
        else { return nil }
        let monitor = controller.workspaceManager.monitor(byId: monitorId)
        let visibility = DesktopTileFrameVisibility(
            isTilingPaused: controller.isTilingPaused || !controller.isEnabled,
            hasFullscreenWindow: engine.columns(in: workspaceId).contains { column in
                column.windowNodes.contains { $0.isFullscreen }
            },
            isOverviewOpen: controller.isOverviewOpen(),
            isDisplayCoveredBySystemSpace: controller.isLockScreenActive
                || monitor.map { controller.workspaceManager.spaceTopology.isDisplayShowingFullscreenSpace(on: $0) }
                == true,
            isTileOffDisplay: tile.isParked || !DesktopTileFrameGeometry.panelRect(frame: frame).intersects(displayFrame),
            isTiledDisplay: controller.workspaceManager.monitor(for: workspaceId)?.id == monitorId
        )
        return DesiredDesktopTileFrame(
            monitorId: monitorId,
            frame: frame,
            displayFrame: displayFrame,
            isVisible: visibility.isVisible,
            isSelected: isDesktopTileSelected(in: workspaceId)
        )
    }
}
