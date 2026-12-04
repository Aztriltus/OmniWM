// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// The visible frame drawn around the desktop tile on the real desktop, and the rectangle floating windows are kept
/// inside so they never rest on or past it. Pure: rectangles in, rectangles out (AppKit coordinates, y up).
enum DesktopTileFrameGeometry {
    /// The frame's own line, in points. Floating windows stay inside it.
    static let borderWidth: CGFloat = 1
    /// A second, darker line just outside the frame, so it reads on light wallpapers too.
    static let outerLineWidth: CGFloat = 1
    /// The corner radius of the Overview's window cards, so the frame reads as the same kind of rectangle.
    static let cornerRadius: CGFloat = 10
    /// How far the frame sits inside the tile's column rectangle. The strip already leaves the gap between columns
    /// around that rectangle, so the frame's edges line up with the edges of the neighbouring windows.
    static let gapInset: CGFloat = 0

    /// The rectangle the frame's line is drawn on: the tile's rectangle less `inset` on every side. Nil when nothing
    /// is left to draw.
    static func frameRect(tile: CGRect, inset: CGFloat = gapInset) -> CGRect? {
        guard isUsable(tile) else { return nil }
        let rect = tile.insetBy(dx: inset, dy: inset)
        return rect.width > 2 * borderWidth && rect.height > 2 * borderWidth ? rect : nil
    }

    /// The rectangle floating windows are kept inside: the frame less its border. Falls back to the tile's own
    /// rectangle when the tile is too small to hold a frame.
    static func innerRect(tile: CGRect, inset: CGFloat = gapInset) -> CGRect {
        guard let frame = frameRect(tile: tile, inset: inset) else { return tile }
        return frame.insetBy(dx: borderWidth, dy: borderWidth)
    }

    /// How far either side of the frame's left and right lines a press grabs that edge to resize the tile, in points.
    /// The strip's gap between columns is 6 pt, so outside the frame the grab covers the gap and stops at the
    /// neighbouring window.
    static let edgeGrabWidth: CGFloat = 6

    /// The panel that draws the frame: the frame and the outer line around it, widened to the edge grab on the left
    /// and right.
    static func panelRect(frame: CGRect) -> CGRect {
        frame.insetBy(dx: -max(outerLineWidth, edgeGrabWidth), dy: -outerLineWidth)
    }

    /// Where a press at `point` lands. The panel sits below every app window, so a press that reaches it is on the
    /// tile's empty area or the gap beside it: within `edgeGrabWidth` of the frame's left or right line, over its full
    /// height, it grabs that edge (the nearer one when the two zones meet); elsewhere inside the frame or on its line
    /// it selects the tile. Either way it never reaches the wallpaper, so macOS does not sweep the windows aside to
    /// show the desktop.
    static func hitZone(at point: CGPoint, frame: CGRect) -> DesktopTileFrameHitZone {
        guard isUsable(frame), point.x.isFinite, point.y.isFinite else { return .outside }
        let panel = panelRect(frame: frame)
        guard point.y >= panel.minY, point.y <= panel.maxY else { return .outside }
        let toLeft = abs(point.x - frame.minX)
        let toRight = abs(point.x - frame.maxX)
        if min(toLeft, toRight) <= edgeGrabWidth {
            return toLeft <= toRight ? .leftEdge : .rightEdge
        }
        return panel.contains(point) && point.x > frame.minX && point.x < frame.maxX ? .inside : .outside
    }

    /// Whether a press at `point` is the panel's to take: on an edge or inside the frame.
    static func catchesClick(at point: CGPoint, frame: CGRect) -> Bool {
        hitZone(at: point, frame: frame) != .outside
    }

    private static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
    }
}

/// A left or right edge of the desktop tile's frame.
enum DesktopTileFrameEdge: Equatable, Sendable, CustomStringConvertible {
    case left
    case right

    var description: String {
        self == .left ? "left" : "right"
    }
}

/// Where a press on the frame's panel lands (`DesktopTileFrameGeometry.hitZone`).
enum DesktopTileFrameHitZone: Equatable, Sendable {
    /// Grabs the left edge: a drag resizes the tile, keeping its right edge still.
    case leftEdge
    /// Grabs the right edge: a drag resizes the tile, keeping its left edge still.
    case rightEdge
    /// The tile's empty area: a click selects the tile.
    case inside
    case outside

    var edge: DesktopTileFrameEdge? {
        switch self {
        case .leftEdge: .left
        case .rightEdge: .right
        case .inside, .outside: nil
        }
    }
}

/// Whether the frame is shown. One decision table for every reason it hides.
struct DesktopTileFrameVisibility: Equatable {
    var isTilingPaused = false
    /// A tiled window is in tiler fullscreen on this display.
    var hasFullscreenWindow = false
    var isOverviewOpen = false
    /// The display is showing a native fullscreen Space of another app, or the lock screen.
    var isDisplayCoveredBySystemSpace = false
    /// The tile's column is parked off screen, or its rectangle misses the display.
    var isTileOffDisplay = false
    /// This display holds the strip the tile belongs to.
    var isTiledDisplay = true

    var isVisible: Bool {
        !isTilingPaused && !hasFullscreenWindow && !isOverviewOpen && !isDisplayCoveredBySystemSpace
            && !isTileOffDisplay && isTiledDisplay
    }
}

/// How the frame's two lines are drawn: the frame's own line (white, or the system accent colour while the tile is
/// selected) and a black line just outside it, as opacities. Stronger under Increase Contrast, and a little stronger
/// under Reduce Transparency. Selected, the frame's line is the accent colour at full strength and 2 pt; nothing else
/// changes.
struct DesktopTileFrameStyle: Equatable {
    enum LineColor: Equatable {
        case white
        case accent
    }

    let lineOpacity: CGFloat
    let outerLineOpacity: CGFloat
    var lineColor: LineColor = .white
    var lineWidth: CGFloat = DesktopTileFrameGeometry.borderWidth

    /// The selected frame's line width, in points.
    static let selectedLineWidth: CGFloat = 2
    /// How long the switch between the two looks takes, in seconds.
    static let selectionTransition: CFTimeInterval = 0.15

    static func resolved(
        reduceTransparency: Bool,
        increaseContrast: Bool,
        isSelected: Bool = false
    ) -> DesktopTileFrameStyle {
        let outerLineOpacity: CGFloat = increaseContrast ? 0.6 : reduceTransparency ? 0.35 : 0.2
        if isSelected {
            return DesktopTileFrameStyle(
                lineOpacity: 1, outerLineOpacity: outerLineOpacity, lineColor: .accent, lineWidth: selectedLineWidth
            )
        }
        let lineOpacity: CGFloat = increaseContrast ? 0.8 : reduceTransparency ? 0.5 : 0.28
        return DesktopTileFrameStyle(lineOpacity: lineOpacity, outerLineOpacity: outerLineOpacity)
    }
}
