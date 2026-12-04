// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

/// The fitted strip as the drop resolver sees it, in Overview layout coordinates (y up). Built from the layout as it
/// was when the drag began, so the target never chases the windows it moves.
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
        /// The line it is on, top line first.
        var line = 0
    }

    /// Where a drop counts at all: the screen.
    let bounds: CGRect
    /// In strip order.
    let columns: [Column]
    /// Each line's band, top line first.
    let lineFrames: [CGRect]
}

/// What the dragged window is and how it is held.
struct OverviewDraggedWindow: Equatable {
    let handle: WindowHandle
    /// The size it takes when it lands in the desktop tile, in layout points.
    let tileSize: CGSize
    /// Where the pointer holds it, as shares of its frame (0,0 is the minimum corner).
    let grab: CGPoint
}

/// One part of the scene that means one kind of drop.
enum OverviewDropZone: Equatable {
    /// The left or right part of a column: a new column right before or after it.
    case columnSide(column: Int, after: Bool)
    /// The upper or lower half of a row in the middle of a column: stacked above or below that window.
    case row(column: Int, window: WindowHandle, above: Bool)
    /// The middle of a tabbed column: joins it as a tab.
    case tab(column: Int)
    /// Anywhere on the desktop tile: floats there.
    case desktopTile(column: Int)
    /// A gap, the start or the empty end of a line: a new column before the column at `insertBefore` (strip order;
    /// `columns.count` is the end of the strip).
    case between(line: Int, insertBefore: Int)
    /// Below the last line: a new column at the end of the strip.
    case end
}

struct OverviewDropRegion: Equatable {
    let zone: OverviewDropZone
    let rect: CGRect
}

/// The zone under the pointer and what dropping there does; `drop` is nil when it would change nothing.
struct OverviewDropTarget: Equatable {
    let zone: OverviewDropZone
    let drop: NiriOverviewDrop?
}

enum OverviewDropResolver {
    /// The share of a column's width, at each side, that means "a new column on this side".
    static let sideShare: CGFloat = 0.3
    /// How far (points) the pointer must be inside a new zone before the target leaves the old one.
    static let hysteresis: CGFloat = 6

    /// What dropping at `point` would do. `previous` is the zone shown until now: the target only moves on once the
    /// pointer is `hysteresis` points clear of it.
    static func resolve(
        at point: CGPoint,
        dragging dragged: OverviewDraggedWindow,
        in scene: OverviewDropScene,
        previous: OverviewDropZone? = nil
    ) -> OverviewDropTarget? {
        guard let zone = zone(at: point, in: scene, previous: previous) else { return nil }
        return OverviewDropTarget(zone: zone, drop: drop(for: zone, at: point, dragging: dragged, in: scene))
    }

    static func zone(
        at point: CGPoint,
        in scene: OverviewDropScene,
        previous: OverviewDropZone? = nil
    ) -> OverviewDropZone? {
        guard scene.bounds.contains(point) else { return nil }
        let regions = regions(in: scene)
        if let previous, let held = regions.first(where: { $0.zone == previous }),
           held.rect.insetBy(dx: -hysteresis, dy: -hysteresis).contains(point)
        {
            return previous
        }
        return regions.first { $0.rect.contains(point) }?.zone
    }

    /// Every zone of the scene and the rectangle it covers. Together they tile the scene's bounds: each line's band
    /// (stretched halfway into the space between lines) is cut into columns and the gaps around them; whatever is
    /// below the last line is the end of the strip.
    static func regions(in scene: OverviewDropScene) -> [OverviewDropRegion] {
        guard !scene.columns.isEmpty, !scene.lineFrames.isEmpty else {
            return [OverviewDropRegion(zone: .end, rect: scene.bounds)]
        }
        var regions: [OverviewDropRegion] = []
        let bands = lineBands(scene)
        for (line, band) in bands.enumerated() {
            let onLine = scene.columns.indices.filter { scene.columns[$0].line == line }
            var left = scene.bounds.minX
            for index in onLine {
                let column = scene.columns[index]
                regions.append(OverviewDropRegion(
                    zone: .between(line: line, insertBefore: index),
                    rect: CGRect(x: left, y: band.minY, width: max(0, column.frame.minX - left), height: band.height)
                ))
                regions += columnRegions(index, column, band: band)
                left = column.frame.maxX
            }
            regions.append(OverviewDropRegion(
                zone: .between(line: line, insertBefore: (onLine.last ?? -1) + 1),
                rect: CGRect(x: left, y: band.minY, width: max(0, scene.bounds.maxX - left), height: band.height)
            ))
        }
        let bottom = bands.last?.minY ?? scene.bounds.maxY
        regions.append(OverviewDropRegion(
            zone: .end,
            rect: CGRect(
                x: scene.bounds.minX, y: scene.bounds.minY,
                width: scene.bounds.width, height: max(0, bottom - scene.bounds.minY)
            )
        ))
        return regions
    }

    /// What a zone does to the dragged window, or nil when it would leave it where it is.
    static func drop(
        for zone: OverviewDropZone,
        at point: CGPoint,
        dragging dragged: OverviewDraggedWindow,
        in scene: OverviewDropScene
    ) -> NiriOverviewDrop? {
        let columns = scene.columns
        switch zone {
        case let .columnSide(index, after):
            return newColumn(at: after ? index + 1 : index, dragging: dragged, in: scene)
        case let .between(_, insertBefore):
            return newColumn(at: insertBefore, dragging: dragged, in: scene)
        case .end:
            return newColumn(at: columns.count, dragging: dragged, in: scene)
        case let .row(_, window, above):
            guard window != dragged.handle else { return nil }
            // Upper half (y-up) joins as the row above the target, lower half as the row below.
            return .beside(target: window.token, position: above ? .after : .before)
        case let .tab(index):
            let column = columns[index]
            guard !column.members.contains(dragged.handle), let shown = column.windows.first else { return nil }
            return .beside(target: shown.handle.token, position: .after)
        case let .desktopTile(index):
            return .desktopTile(relativeFrame: tileFrame(at: point, dragging: dragged, in: columns[index].frame))
        }
    }

    /// A new column before the column at `index` (or at the end). Nil when the dragged window is alone in its own
    /// column and that column is right there: it would land where it is.
    private static func newColumn(
        at index: Int,
        dragging dragged: OverviewDraggedWindow,
        in scene: OverviewDropScene
    ) -> NiriOverviewDrop? {
        let columns = scene.columns
        if let origin = columns.firstIndex(where: { $0.members.contains(dragged.handle) }),
           columns[origin].members.count == 1, !columns[origin].isDesktopTile,
           index == origin || index == origin + 1
        {
            return nil
        }
        return newColumn(before: index, in: scene)
    }

    /// A new column before the column at `index`, or at the end. An empty desktop tile has no window to name it by.
    private static func newColumn(before index: Int, in scene: OverviewDropScene) -> NiriOverviewDrop {
        guard scene.columns.indices.contains(index) else { return .newColumn(before: nil) }
        let column = scene.columns[index]
        if let first = column.members.first { return .newColumn(before: first.token) }
        return column.isDesktopTile ? .newColumnBeforeDesktopTile : .newColumn(before: nil)
    }

    /// Where the desktop tile itself would move if dropped at `point`: it moves like a column, so any part of another
    /// column means before or after it, by side; nil over the tile or beside where it already is.
    static func resolveTileMove(
        at point: CGPoint,
        in scene: OverviewDropScene,
        previous: OverviewDropZone? = nil
    ) -> OverviewDropTarget? {
        guard let zone = zone(at: point, in: scene, previous: previous),
              let tile = scene.columns.firstIndex(where: \.isDesktopTile)
        else { return nil }
        let columns = scene.columns
        let index: Int?
        switch zone {
        case let .columnSide(column, after): index = after ? column + 1 : column
        case let .row(column, _, _), let .tab(column):
            index = point.x < columns[column].frame.midX ? column : column + 1
        case let .between(_, insertBefore): index = insertBefore
        case .end: index = columns.count
        case .desktopTile: index = nil
        }
        guard let index, index != tile, index != tile + 1 else { return OverviewDropTarget(zone: zone, drop: nil) }
        let before = columns.indices.contains(index) ? columns[index].members.first?.token : nil
        if columns.indices.contains(index), before == nil { return OverviewDropTarget(zone: zone, drop: nil) }
        return OverviewDropTarget(zone: zone, drop: .moveDesktopTile(before: before))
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

    /// Each line's band, stretched halfway into the space between lines; the first reaches the top of the scene.
    private static func lineBands(_ scene: OverviewDropScene) -> [CGRect] {
        let lines = scene.lineFrames
        return lines.indices.map { index in
            let top = index == 0 ? scene.bounds.maxY : (lines[index - 1].minY + lines[index].maxY) / 2
            let bottom = index + 1 < lines.count
                ? (lines[index].minY + lines[index + 1].maxY) / 2
                : max(scene.bounds.minY, lines[index].minY - OverviewFitLayout.lineGap / 2)
            return CGRect(x: scene.bounds.minX, y: bottom, width: scene.bounds.width, height: max(0, top - bottom))
        }
    }

    /// A column's zones across the full height of its line's band: its sides, and its middle split into rows.
    private static func columnRegions(
        _ index: Int,
        _ column: OverviewDropScene.Column,
        band: CGRect
    ) -> [OverviewDropRegion] {
        let frame = CGRect(x: column.frame.minX, y: band.minY, width: column.frame.width, height: band.height)
        if column.isDesktopTile {
            return [OverviewDropRegion(zone: .desktopTile(column: index), rect: frame)]
        }
        let side = frame.width * sideShare
        let middle = CGRect(x: frame.minX + side, y: frame.minY, width: frame.width - side * 2, height: frame.height)
        var regions = [
            OverviewDropRegion(
                zone: .columnSide(column: index, after: false),
                rect: CGRect(x: frame.minX, y: frame.minY, width: side, height: frame.height)
            ),
            OverviewDropRegion(
                zone: .columnSide(column: index, after: true),
                rect: CGRect(x: middle.maxX, y: frame.minY, width: side, height: frame.height)
            )
        ]
        if column.isTabbed || column.windows.isEmpty {
            regions.append(OverviewDropRegion(zone: .tab(column: index), rect: middle))
            return regions
        }
        // Rows top first; each owns down to halfway into the gap below it, the last down to the band's bottom.
        let rows = column.windows.sorted { $0.frame.midY > $1.frame.midY }
        var top = middle.maxY
        for (position, row) in rows.enumerated() {
            let bottom = position + 1 < rows.count ? (row.frame.minY + rows[position + 1].frame.maxY) / 2 : middle.minY
            let split = min(max(row.frame.midY, bottom), top)
            regions.append(OverviewDropRegion(
                zone: .row(column: index, window: row.handle, above: true),
                rect: CGRect(x: middle.minX, y: split, width: middle.width, height: top - split)
            ))
            regions.append(OverviewDropRegion(
                zone: .row(column: index, window: row.handle, above: false),
                rect: CGRect(x: middle.minX, y: bottom, width: middle.width, height: split - bottom)
            ))
            top = bottom
        }
        return regions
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
                isDesktopTile: column.isDesktopTile,
                line: column.line
            )
        }
        return OverviewDropScene(bounds: section.sectionFrame, columns: columns, lineFrames: section.lineFrames)
    }
}

extension OverviewLayout {
    /// The desktop tile whose column contains `point` (layout coordinates), for picking the tile itself up.
    func desktopTileColumn(at point: CGPoint) -> (WorkspaceDescriptor.ID, OverviewNiriColumn)? {
        for (workspaceId, columns) in niriColumnsByWorkspace {
            if let tile = columns.first(where: { $0.isDesktopTile && $0.frame.contains(point) }) {
                return (workspaceId, tile)
            }
        }
        return nil
    }
}

extension OverviewLayout {
    /// Where a window floating outside the desktop tile lands when dropped at `point`: the desktop frame it would get.
    func floatingDropFrame(at point: CGPoint, size: CGSize, monitor: Monitor) -> (
        workspaceId: WorkspaceDescriptor.ID,
        frame: CGRect
    )? {
        guard size.hasFinitePositiveDimensions() else { return nil }
        let adjustedPoint = CGPoint(x: point.x, y: point.y + scrollOffset)
        guard let section = workspaceSection(at: point), section.visibleFrame.contains(adjustedPoint),
              let scale = section.windows.first?.contentScale, scale.isFinite, scale > 0
        else { return nil }
        let area = section.visibleFrame
        let proposed = CGRect(
            x: monitor.frame.midX + (adjustedPoint.x - area.midX) / scale - size.width / 2,
            y: monitor.frame.midY + (adjustedPoint.y - area.midY) / scale - size.height / 2,
            width: size.width,
            height: size.height
        )
        return (section.workspaceId, FloatingFrameGeometry.clamped(proposed, in: monitor.visibleFrame))
    }
}
