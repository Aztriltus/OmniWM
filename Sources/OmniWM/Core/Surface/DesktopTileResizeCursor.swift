// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Whether the tile frame shows the horizontal resize cursor and highlights an edge. Pure, so the rules are testable:
/// shown while a drag on an edge lasts, wherever the pointer goes; otherwise only while the pointer is over an edge
/// zone with the frame itself under it (no other window above that point); never while the frame is hidden (Overview
/// open, tiling paused, tile off the display).
enum DesktopTileResizeCursor {
    static func shows(
        pointerInEdgeZone: Bool,
        frameUnderPointer: Bool,
        dragging: Bool,
        frameShown: Bool
    ) -> Bool {
        guard frameShown else { return false }
        if dragging { return true }
        return pointerInEdgeZone && frameUnderPointer
    }

    /// The edge drawn highlighted (3 pt, accent colour): the dragged edge during a drag, else the hovered edge when
    /// the cursor shows. Nil when nothing is highlighted.
    static func highlightedEdge(
        hovered: DesktopTileFrameEdge?,
        frameUnderPointer: Bool,
        dragging: DesktopTileFrameEdge?,
        frameShown: Bool
    ) -> DesktopTileFrameEdge? {
        guard shows(
            pointerInEdgeZone: hovered != nil,
            frameUnderPointer: frameUnderPointer,
            dragging: dragging != nil,
            frameShown: frameShown
        ) else { return nil }
        return dragging ?? hovered
    }

    /// Whether the frame's panel is the window under the pointer. `reported` is the window the window server put in
    /// the event; only when it is missing is `query` asked (one window-server round trip, and the caller asks only
    /// inside an edge zone). Another window above the point, or no answer at all, keeps its own cursor.
    static func frameUnderPointer(reported: Int?, panelWindowNumber: Int, query: () -> Int?) -> Bool {
        guard panelWindowNumber > 0 else { return false }
        if let reported, reported > 0 { return reported == panelWindowNumber }
        guard let queried = query(), queried > 0 else { return false }
        return queried == panelWindowNumber
    }
}

/// Who owns the cursor, and when to set it. The resize cursor is asserted on every sighting (a pointer move in a zone
/// or during a drag), because the active app resets a background app's cursor whenever it sets its own; the arrow is
/// put back exactly once when it stops showing. A safety restores the arrow if no sighting arrived for
/// `safetyTimeout` and the pointer, looked at afresh, no longer calls for it, so the resize cursor is never left
/// stuck by a missed leave or release.
struct DesktopTileResizeCursorOwnership: Equatable {
    enum Action: Equatable {
        case assertResize
        case restoreArrow
        case none
    }

    static let safetyTimeout: TimeInterval = 2

    private(set) var ownsCursor = false
    private(set) var lastSighting: TimeInterval?

    mutating func update(shows: Bool, at now: TimeInterval) -> Action {
        if shows {
            ownsCursor = true
            lastSighting = now
            return .assertResize
        }
        guard ownsCursor else { return .none }
        ownsCursor = false
        lastSighting = nil
        return .restoreArrow
    }

    /// The safety check is due: the cursor is owned and no sighting arrived for `safetyTimeout`.
    func isSafetyCheckDue(at now: TimeInterval) -> Bool {
        guard ownsCursor, let lastSighting else { return false }
        return now - lastSighting >= Self.safetyTimeout
    }

    /// Runs the safety: when due, `showsNow` (the pointer looked at afresh) either keeps the cursor, counted as a
    /// sighting, or puts the arrow back.
    mutating func checkSafety(at now: TimeInterval, showsNow: Bool) -> Action {
        guard isSafetyCheckDue(at: now) else { return .none }
        return update(shows: showsNow, at: now)
    }
}

extension DesktopTileFrameGeometry {
    /// A window-server (Quartz) screen point, y down from the top of the primary display, in AppKit's screen
    /// coordinates, y up from its bottom. Both are global and in points, so displays left of or below the primary
    /// one (negative origins) map the same way.
    static func appKitPoint(fromWindowServer point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// The edge whose zone holds a screen point, with the tile's frame in screen coordinates (AppKit, y up). Nil
    /// inside the frame, outside it, or past its top and bottom.
    static func edge(atScreenPoint point: CGPoint, screenFrame: CGRect) -> DesktopTileFrameEdge? {
        hitZone(at: point, frame: screenFrame).edge
    }
}

/// How the hovered or dragged edge is drawn: the straight part of that side of the frame, 3 pt, in the accent
/// colour, inside the tile's rectangle like the selected line.
enum DesktopTileFrameEdgeHighlightStyle {
    static let lineWidth: CGFloat = 3
    /// The fade in and out, in seconds.
    static let transition: CFTimeInterval = 0.12

    /// The segment's two ends, in the frame's coordinates: the side's straight run between the rounded corners.
    static func segment(edge: DesktopTileFrameEdge, frame: CGRect) -> (CGPoint, CGPoint) {
        let x = edge == .left ? frame.minX + lineWidth / 2 : frame.maxX - lineWidth / 2
        let inset = min(DesktopTileFrameGeometry.cornerRadius, frame.height / 2)
        return (CGPoint(x: x, y: frame.minY + inset), CGPoint(x: x, y: frame.maxY - inset))
    }

    static func path(edge: DesktopTileFrameEdge, frame: CGRect) -> CGPath {
        let (start, end) = segment(edge: edge, frame: frame)
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        return path
    }
}
