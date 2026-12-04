// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

/// What is being dragged in Overview.
enum OverviewDragItem: Equatable {
    case window(WindowHandle)
    /// The desktop tile itself, picked up by its empty space; it moves like a column.
    case desktopTile
}

/// Where the dragged item would land, named against the strip without it. The strip without the dragged item is the
/// same whatever drop is previewed, so one place has exactly one name: "after column 2" and "before column 3" are both
/// `.column(3)`, "below a" and "above b" (b right under a) are both `.row(column:row:)` with b's row.
enum OverviewDropPlacement: Hashable {
    /// Its own column, before column `index` of the strip without it (`columns.count` is the end of the strip).
    case column(Int)
    /// A new row of `column`, at `row` counted from the top (0 is above its top window, `rows.count` below the last).
    case row(column: Int, row: Int)
    /// A tab of the tabbed `column`.
    case tab(column: Int)
    /// Floating in the desktop tile, where the pointer holds it.
    case desktopTile
}

/// The strip as it is drawn now (the previewed outcome, at the cards' target frames), without the dragged item, in
/// Overview layout coordinates (y up). Drop targets are found in it, so the place the pointer is over is the place
/// the user sees.
struct OverviewDropScene: Equatable {
    struct Window: Equatable {
        let handle: WindowHandle
        let frame: CGRect
    }

    struct Column: Equatable {
        let frame: CGRect
        /// Members as drawn, without the dragged window; for a tabbed column only the shown tab.
        let windows: [Window]
        /// Every member, shown or not, without the dragged window; the first one names the column in a drop.
        let members: [WindowHandle]
        var isTabbed = false
        var isDesktopTile = false
        /// The line it is on, top line first.
        var line = 0
        /// The dragged window is (also) in this column as drawn now.
        var holdsDragged = false
    }

    /// Where a drop counts at all: the screen.
    let bounds: CGRect
    /// In strip order, without the dragged item's own column when it held nothing else.
    let columns: [Column]
    /// Each line's band, top line first.
    let lineFrames: [CGRect]
    /// Where the arrangement drawn now puts the dragged item.
    var shown: OverviewDropPlacement?
    /// The reserved slot: the frame the dragged item takes in the arrangement drawn now. Nil while it floats in the
    /// desktop tile, where the dragged card itself shows where it lands.
    var slot: CGRect?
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
    /// A stacking band is this share of a card's height, at its top or its bottom.
    static let stackBandShare: CGFloat = 0.22
    /// Stacking needs the pointer within this middle share of the card's width.
    static let stackWidthShare: CGFloat = 0.6

    /// The placement the zone under `point` means, in the arrangement drawn now. Nil outside the screen.
    ///
    /// Over a column: its left half is a new column before it, its right half one after it. Over a window card, the
    /// top or bottom `stackBandShare` of its height within the middle `stackWidthShare` of its width stacks above or
    /// below that window; a tabbed column's top band takes it as a tab. Gaps, line starts and line ends are a new
    /// column there, below the last line the end of the strip, and the desktop tile floats the window. The desktop
    /// tile itself (`draggingTile`) only moves between columns, so it reads every column by halves.
    static func placement(
        at point: CGPoint,
        in scene: OverviewDropScene,
        draggingTile: Bool = false
    ) -> OverviewDropPlacement? {
        guard scene.bounds.contains(point) else { return nil }
        let columns = scene.columns
        guard !columns.isEmpty, !scene.lineFrames.isEmpty else { return .column(columns.count) }
        guard let line = lineBands(scene).firstIndex(where: { point.y >= $0.minY && point.y <= $0.maxY }) else {
            return .column(columns.count)
        }
        let onLine = columns.indices.filter { columns[$0].line == line }
        guard !onLine.isEmpty else {
            // A line drawn only for the dragged item: the strip continues with the next line's first column.
            return .column(columns.indices.first { columns[$0].line > line } ?? columns.count)
        }
        if let index = onLine.first(where: { point.x >= columns[$0].frame.minX && point.x <= columns[$0].frame.maxX }) {
            let column = columns[index]
            if column.isDesktopTile, !draggingTile { return .desktopTile }
            if !draggingTile, let stack = stacking(at: point, column: column, index: index) { return stack }
            return .column(point.x < column.frame.midX ? index : index + 1)
        }
        // A gap: before the first column to the right on this line, or after the line's last column.
        return .column(onLine.first { columns[$0].frame.minX > point.x } ?? onLine[onLine.count - 1] + 1)
    }

    /// A stacking band of one of `column`'s cards under `point`, if any.
    private static func stacking(
        at point: CGPoint,
        column: OverviewDropScene.Column,
        index: Int
    ) -> OverviewDropPlacement? {
        if column.isTabbed {
            guard inStackBand(point, card: column.frame, top: true) else { return nil }
            return .tab(column: index)
        }
        let rows = column.windows.sorted { $0.frame.midY > $1.frame.midY }
        for (row, window) in rows.enumerated() {
            if inStackBand(point, card: window.frame, top: true) { return .row(column: index, row: row) }
            if inStackBand(point, card: window.frame, top: false) { return .row(column: index, row: row + 1) }
        }
        return nil
    }

    /// Whether `point` is in the top (or bottom) stacking band of `card`, within the middle of its width.
    static func inStackBand(_ point: CGPoint, card: CGRect, top: Bool) -> Bool {
        guard card.width > 0, card.height > 0 else { return false }
        let side = card.width * (1 - stackWidthShare) / 2
        guard point.x >= card.minX + side, point.x <= card.maxX - side else { return false }
        let band = card.height * stackBandShare
        return top
            ? point.y >= card.maxY - band && point.y <= card.maxY
            : point.y >= card.minY && point.y <= card.minY + band
    }

    /// What landing the dragged window at `placement` does to the strip; nil when it would leave it where it was when
    /// the drag began (`origin`). Moving inside the desktop tile always places it again.
    static func drop(
        for placement: OverviewDropPlacement,
        at point: CGPoint,
        dragging dragged: OverviewDraggedWindow,
        in scene: OverviewDropScene,
        origin: OverviewDropPlacement?
    ) -> NiriOverviewDrop? {
        if placement == origin, placement != .desktopTile { return nil }
        let columns = scene.columns
        switch placement {
        case let .column(index):
            guard columns.indices.contains(index) else { return .newColumn(before: nil) }
            let column = columns[index]
            if let first = column.members.first { return .newColumn(before: first.token) }
            guard column.isDesktopTile else { return .newColumn(before: nil) }
            // An empty tile has no window to name it by; a window that is the tile's only member names it itself.
            return column.holdsDragged ? .newColumn(before: dragged.handle.token) : .newColumnBeforeDesktopTile
        case let .row(index, row):
            guard columns.indices.contains(index) else { return nil }
            let rows = columns[index].windows.sorted { $0.frame.midY > $1.frame.midY }
            guard let last = rows.last else { return nil }
            // Niri order runs bottom to top here: `.after` is above the target on screen, `.before` below it.
            return row < rows.count
                ? .beside(target: rows[row].handle.token, position: .after)
                : .beside(target: last.handle.token, position: .before)
        case let .tab(index):
            guard columns.indices.contains(index),
                  let shown = columns[index].windows.first?.handle ?? columns[index].members.first
            else { return nil }
            return .beside(target: shown.token, position: .after)
        case .desktopTile:
            guard let tile = columns.first(where: \.isDesktopTile) else { return nil }
            return .desktopTile(relativeFrame: tileFrame(at: point, dragging: dragged, in: tile.frame))
        }
    }

    /// Where the desktop tile itself moves when dropped at `placement`; nil when that is where it was (`origin`).
    static func tileMove(
        for placement: OverviewDropPlacement,
        in scene: OverviewDropScene,
        origin: OverviewDropPlacement?
    ) -> NiriOverviewDrop? {
        guard placement != origin, case let .column(index) = placement else { return nil }
        guard scene.columns.indices.contains(index) else { return .moveDesktopTile(before: nil) }
        return scene.columns[index].members.first.map { .moveDesktopTile(before: $0.token) }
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
        return DesktopTileGeometry.normalized(DesktopTileGeometry.clamped(frame, in: DesktopTileFrameGeometry.innerRect(tile: tile)), in: tile)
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
}

extension OverviewLayout {
    /// The drop scene of one strip as this layout draws it, without `item`, with where this layout puts `item`.
    func dropScene(for workspaceId: WorkspaceDescriptor.ID, dragging item: OverviewDragItem) -> OverviewDropScene? {
        guard let section = workspaceSections.first(where: { $0.workspaceId == workspaceId }) else { return nil }
        var columns: [OverviewDropScene.Column] = []
        var shown: OverviewDropPlacement?
        var slot: CGRect?
        for column in niriColumnsByWorkspace[workspaceId] ?? [] {
            let index = columns.count
            var dragged: WindowHandle?
            switch item {
            case .desktopTile:
                if column.isDesktopTile {
                    shown = .column(index)
                    slot = column.frame
                    continue
                }
            case let .window(handle):
                if column.windowHandles.contains(handle) {
                    dragged = handle
                    let frame = window(for: handle)?.overviewFrame
                    if column.isDesktopTile {
                        shown = .desktopTile
                    } else if column.windowHandles.count == 1 {
                        shown = .column(index)
                        slot = frame
                        continue
                    } else if column.isTabbed {
                        shown = .tab(column: index)
                        slot = frame
                    } else {
                        let rows = column.windowHandles.compactMap { self.window(for: $0) }
                            .sorted { $0.overviewFrame.midY > $1.overviewFrame.midY }
                        shown = .row(column: index, row: rows.firstIndex { $0.handle == handle } ?? 0)
                        slot = frame
                    }
                }
            }
            columns.append(OverviewDropScene.Column(
                frame: column.frame,
                windows: column.windowHandles.compactMap { handle in
                    guard handle != dragged, let window = window(for: handle), window.isDisplayed else { return nil }
                    return OverviewDropScene.Window(handle: handle, frame: window.overviewFrame)
                },
                members: column.windowHandles.filter { $0 != dragged },
                isTabbed: column.isTabbed,
                isDesktopTile: column.isDesktopTile,
                line: column.line,
                holdsDragged: dragged != nil
            ))
        }
        return OverviewDropScene(
            bounds: section.sectionFrame,
            columns: columns,
            lineFrames: section.lineFrames,
            shown: shown,
            slot: slot
        )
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
