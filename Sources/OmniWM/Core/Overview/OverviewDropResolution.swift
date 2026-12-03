// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

/// The strip as the drop resolver sees it: columns and the gaps between them, in Overview layout coordinates.
/// Built from the layout as it was when the drag began, so the target never chases the windows it moves.
struct OverviewDropScene: Equatable {
    struct Window: Equatable {
        let handle: WindowHandle
        let frame: CGRect
    }

    struct Column: Equatable {
        let frame: CGRect
        /// Members as drawn; for a tabbed column only the shown tab.
        let windows: [Window]
        /// Every member, shown or not; the first one names the column in `NiriOverviewDrop.newColumn(before:)`.
        let members: [WindowHandle]
        var isTabbed = false
        var isDesktopTile = false
    }

    struct Gap: Equatable {
        let frame: CGRect
        /// The column right of the gap; nil past the last column.
        let before: WindowHandle?
    }

    let ribbon: CGRect
    let columns: [Column]
    let gaps: [Gap]
}

/// What the dragged window is and how it is held.
struct OverviewDraggedWindow: Equatable {
    let handle: WindowHandle
    /// The size it takes when it lands in the desktop tile, in layout points.
    let tileSize: CGSize
    /// Where the pointer holds it, as shares of its frame (0,0 is the minimum corner).
    let grab: CGPoint
}

enum OverviewDropResolver {
    /// What dropping at `point` would do, or nil when it would change nothing (outside the strip, or back where the
    /// window came from).
    static func resolve(
        at point: CGPoint,
        dragging dragged: OverviewDraggedWindow,
        in scene: OverviewDropScene
    ) -> NiriOverviewDrop? {
        guard scene.ribbon.contains(point) else { return nil }
        let origin = scene.columns.firstIndex { $0.members.contains(dragged.handle) }
        let leavesColumnEmpty = origin.map { scene.columns[$0].members.count == 1 && !scene.columns[$0].isDesktopTile }
            ?? false

        if let gap = scene.gaps.first(where: { $0.frame.contains(point) }) {
            if let origin, leavesColumnEmpty, isBeside(gap, column: origin, in: scene) { return nil }
            return .newColumn(before: gap.before?.token)
        }

        guard let column = scene.columns.first(where: { $0.frame.contains(point) }) else { return nil }
        if column.isDesktopTile {
            return .desktopTile(relativeFrame: tileFrame(at: point, dragging: dragged, in: column.frame))
        }
        if column.isTabbed {
            guard !column.members.contains(dragged.handle), let shown = column.windows.first else { return nil }
            return .beside(target: shown.handle.token, position: .after)
        }
        guard let target = column.windows.min(by: { distance(point, $0.frame) < distance(point, $1.frame) }),
              target.handle != dragged.handle
        else { return nil }
        // Upper half (y-up) joins as the row above the target, lower half as the row below.
        let above = point.y > target.frame.midY
        return .beside(target: target.handle.token, position: above ? .after : .before)
    }

    /// The dragged window's frame inside the tile, held where the pointer holds it, as shares of the tile.
    static func tileFrame(at point: CGPoint, dragging dragged: OverviewDraggedWindow, in tile: CGRect) -> CGRect {
        let size = dragged.tileSize
        let frame = CGRect(
            x: point.x - size.width * dragged.grab.x,
            y: point.y - size.height * dragged.grab.y,
            width: size.width,
            height: size.height
        )
        return DesktopTileGeometry.normalized(DesktopTileGeometry.clamped(frame, in: tile), in: tile)
    }

    /// Whether `gap` touches the column at `index`: dropping a window that is alone in its column there changes
    /// nothing.
    private static func isBeside(_ gap: OverviewDropScene.Gap, column index: Int, in scene: OverviewDropScene) -> Bool {
        let column = scene.columns[index]
        if gap.before.map(column.members.contains) == true { return true }
        let next = scene.columns.indices.contains(index + 1) ? scene.columns[index + 1].members.first : nil
        return gap.before == next
    }

    private static func distance(_ point: CGPoint, _ frame: CGRect) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }
}

extension OverviewLayout {
    /// The drop scene of one strip, as this layout draws it.
    func dropScene(for workspaceId: WorkspaceDescriptor.ID) -> OverviewDropScene? {
        guard let section = workspaceSections.first(where: { $0.workspaceId == workspaceId }) else { return nil }
        let columns = (niriColumnsByWorkspace[workspaceId] ?? []).map { column in
            OverviewDropScene.Column(
                frame: column.frame,
                windows: column.windowHandles.compactMap { handle in
                    guard let window = window(for: handle), window.isDisplayed else { return nil }
                    return OverviewDropScene.Window(handle: handle, frame: window.overviewFrame)
                },
                members: column.windowHandles,
                isTabbed: column.isTabbed,
                isDesktopTile: column.isDesktopTile
            )
        }
        let firstMember = Dictionary(
            (niriColumnsByWorkspace[workspaceId] ?? []).compactMap { column in
                column.windowHandles.first.map { (column.columnIndex, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let gaps = (niriColumnDropZonesByWorkspace[workspaceId] ?? []).map { zone in
            OverviewDropScene.Gap(frame: zone.frame, before: firstMember[zone.insertIndex])
        }
        return OverviewDropScene(ribbon: section.ribbonFrame, columns: columns, gaps: gaps)
    }
}

enum OverviewFloatingDestination: Equatable {
    case workspace(WorkspaceDescriptor.ID)
}

extension OverviewLayout {
    /// Where a window floating outside the desktop tile lands when dropped at `point`: the desktop frame it would get.
    func floatingDropFrame(at point: CGPoint, size: CGSize, monitor: Monitor) -> (
        workspaceId: WorkspaceDescriptor.ID,
        frame: CGRect
    )? {
        guard size.hasFinitePositiveDimensions() else { return nil }
        let adjustedPoint = CGPoint(x: point.x, y: point.y + scrollOffset)
        guard let section = workspaceSection(at: point), section.visibleFrame.contains(adjustedPoint) else {
            return nil
        }
        let visibleFrame = section.visibleFrame
        let scale = visibleFrame.width / monitor.frame.width
        guard scale.isFinite, scale > 0 else { return nil }
        let proposed = CGRect(
            x: monitor.frame.minX + (adjustedPoint.x - visibleFrame.minX) / scale - size.width / 2,
            y: monitor.frame.minY + (adjustedPoint.y - visibleFrame.minY) / scale - size.height / 2,
            width: size.width,
            height: size.height
        )
        return (section.workspaceId, FloatingFrameGeometry.clamped(proposed, in: monitor.visibleFrame))
    }
}
