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

    /// The panel that draws the frame: the frame and the outer line around it.
    static func panelRect(frame: CGRect) -> CGRect {
        frame.insetBy(dx: -outerLineWidth, dy: -outerLineWidth)
    }

    private static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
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

/// How strongly the frame's two lines are drawn, as opacities of white (the frame's line) and black (the line just
/// outside it). Stronger under Increase Contrast, and a little stronger under Reduce Transparency.
struct DesktopTileFrameStyle: Equatable {
    let lineOpacity: CGFloat
    let outerLineOpacity: CGFloat

    static func resolved(reduceTransparency: Bool, increaseContrast: Bool) -> DesktopTileFrameStyle {
        if increaseContrast { return DesktopTileFrameStyle(lineOpacity: 0.8, outerLineOpacity: 0.6) }
        if reduceTransparency { return DesktopTileFrameStyle(lineOpacity: 0.5, outerLineOpacity: 0.35) }
        return DesktopTileFrameStyle(lineOpacity: 0.28, outerLineOpacity: 0.2)
    }
}
