// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// One drag on an edge of the desktop tile's frame, as the frame's view runs it. Pure, so the rules are testable:
///
/// - The edge is decided once, at the press, from the frame as drawn then. It is never looked at again while the drag
///   lasts, even though the frame moves and resizes under the pointer with every step.
/// - Pointer positions are screen points (AppKit, y up) read from the event's own global location
///   (`DesktopTileEdgeDragPointer.screenPoint`), never from a position relative to the panel, which moves during the
///   drag. The engine measures the drag as the horizontal distance from the press point it is given once.
/// - Every way the drag can stop ends it exactly once: release, Escape, the frame hidden or removed, and a released
///   button seen on a later pointer sample (a lost mouse-up).
struct DesktopTileEdgeDragSession: Equatable {
    private(set) var edge: DesktopTileFrameEdge?
    private(set) var pressScreenPoint: CGPoint?

    var isDragging: Bool {
        edge != nil
    }

    /// A press at `point` on the frame drawn at `screenFrame`: `.began` on an edge zone, nil anywhere else (inside the
    /// frame is a click, outside is nothing). A press while a drag is on does not start another.
    mutating func press(atScreenPoint point: CGPoint, screenFrame: CGRect) -> DesktopTileFrameEdgeDrag? {
        guard !isDragging,
              let edge = DesktopTileFrameGeometry.hitZone(at: point, frame: screenFrame).edge
        else { return nil }
        self.edge = edge
        pressScreenPoint = point
        return .began(edge, point)
    }

    /// A pointer sample while the drag lasts: `.moved` while the button is down; with the button found up, the
    /// mouse-up was missed and the drag ends as a release. Nil when no drag is on.
    mutating func sample(atScreenPoint point: CGPoint, buttonDown: Bool) -> DesktopTileFrameEdgeDrag? {
        guard isDragging else { return nil }
        guard buttonDown else { return end(cancelled: false) }
        return .moved(point)
    }

    /// Ends the drag: `.ended` for a release, `.cancelled` for Escape or a hidden frame. Nil when no drag is on, so
    /// each drag reports its end once.
    mutating func end(cancelled: Bool) -> DesktopTileFrameEdgeDrag? {
        guard isDragging else { return nil }
        edge = nil
        pressScreenPoint = nil
        return cancelled ? .cancelled : .ended
    }

    /// How far the pointer has moved along the strip since the press, in points.
    func horizontalDelta(toScreenPoint point: CGPoint) -> CGFloat? {
        pressScreenPoint.map { point.x - $0.x }
    }
}

/// Where an event's pointer is on screen, in AppKit coordinates (y up).
enum DesktopTileEdgeDragPointer {
    /// The event's global window-server location (y down from the top of the primary display) flipped to AppKit's.
    /// Only when the event carries none is its position in the panel used, converted with the panel's origin; that
    /// conversion goes wrong while the panel moves under the pointer, so it is the last resort.
    static func screenPoint(
        windowServerLocation: CGPoint?,
        primaryScreenHeight: CGFloat?,
        locationInPanel: CGPoint,
        panelOrigin: CGPoint
    ) -> CGPoint {
        if let windowServerLocation, let primaryScreenHeight {
            return DesktopTileFrameGeometry.appKitPoint(
                fromWindowServer: windowServerLocation, primaryScreenHeight: primaryScreenHeight
            )
        }
        return CGPoint(x: locationInPanel.x + panelOrigin.x, y: locationInPanel.y + panelOrigin.y)
    }
}
