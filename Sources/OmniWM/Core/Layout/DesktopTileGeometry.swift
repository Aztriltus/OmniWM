// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// Where a floating window sits inside the desktop tile. A window's place is kept as shares of the tile's
/// rectangle, so it survives the tile moving, changing width and the screen changing. Pure: no engine, no windows.
enum DesktopTileGeometry {
    /// How far a new window steps from one already sitting exactly where it would land.
    static let cascadeStep: CGFloat = 28

    /// `frame` as shares of `tile`: 0 is the tile's minimum edge, 1 its maximum edge, on each axis.
    static func normalized(_ frame: CGRect, in tile: CGRect) -> CGRect {
        let width = max(tile.width, 1)
        let height = max(tile.height, 1)
        return CGRect(
            x: (frame.minX - tile.minX) / width,
            y: (frame.minY - tile.minY) / height,
            width: frame.width / width,
            height: frame.height / height
        )
    }

    /// The frame that `relative` describes in `tile`.
    static func denormalized(_ relative: CGRect, in tile: CGRect) -> CGRect {
        CGRect(
            x: tile.minX + relative.minX * tile.width,
            y: tile.minY + relative.minY * tile.height,
            width: relative.width * tile.width,
            height: relative.height * tile.height
        )
    }

    /// `frame` moved, and shrunk when it is larger than the tile, so it lies inside `tile`. A window is never made
    /// smaller than `minimumSize`; when that minimum is wider than the tile, the window starts at the tile's left
    /// edge and overhangs the right; when it is taller, the window's top meets the tile's top (frames are in AppKit
    /// coordinates, y up) and it overhangs the bottom.
    static func clamped(_ frame: CGRect, in tile: CGRect, minimumSize: CGSize = .zero) -> CGRect {
        let (x, width) = clampedSpan(
            start: frame.minX, length: frame.width, within: tile.minX, tile.width, minimum: minimumSize.width,
            overhangsPastMax: true
        )
        let (y, height) = clampedSpan(
            start: frame.minY, length: frame.height, within: tile.minY, tile.height, minimum: minimumSize.height,
            overhangsPastMax: false
        )
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func clampedSpan(
        start: CGFloat,
        length: CGFloat,
        within origin: CGFloat,
        _ span: CGFloat,
        minimum: CGFloat,
        overhangsPastMax: Bool
    ) -> (start: CGFloat, length: CGFloat) {
        let length = max(min(length, span), max(minimum, 1))
        guard length <= span else { return (overhangsPastMax ? origin : origin + span - length, length) }
        return (min(max(start, origin), origin + span - length), length)
    }

    /// Where a window of `size` lands when it joins the tile: centred, stepped down and right past any window that
    /// already starts exactly there, and kept inside the tile.
    static func placed(
        size: CGSize,
        in tile: CGRect,
        minimumSize: CGSize = .zero,
        occupied: [CGRect] = []
    ) -> CGRect {
        let fitted = clamped(
            CGRect(origin: .zero, size: size),
            in: CGRect(origin: .zero, size: tile.size),
            minimumSize: minimumSize
        ).size
        let centred = CGRect(
            x: tile.midX - fitted.width / 2,
            y: tile.midY - fitted.height / 2,
            width: fitted.width,
            height: fitted.height
        )
        var candidate = clamped(centred, in: tile, minimumSize: minimumSize)
        var steps = 0
        while steps < 64, occupied.contains(where: { sameOrigin($0, candidate) }) {
            let stepped = candidate.offsetBy(dx: cascadeStep, dy: -cascadeStep)
            let next = clamped(stepped, in: tile, minimumSize: minimumSize)
            // Against the tile's corner there is nowhere further to step.
            guard !sameOrigin(next, candidate) else { break }
            candidate = next
            steps += 1
        }
        return candidate
    }

    /// Where a window of `size` lands when it joins the tile from `origin` on screen: kept where it is when its
    /// centre lies inside the tile (pulled in only as far as needed to fit), otherwise `placed`.
    static func arrived(
        size: CGSize,
        origin: CGPoint?,
        in tile: CGRect,
        minimumSize: CGSize = .zero,
        occupied: [CGRect] = []
    ) -> CGRect {
        guard let origin else {
            return placed(size: size, in: tile, minimumSize: minimumSize, occupied: occupied)
        }
        let onScreen = CGRect(origin: origin, size: size)
        guard tile.contains(CGPoint(x: onScreen.midX, y: onScreen.midY)) else {
            return placed(size: size, in: tile, minimumSize: minimumSize, occupied: occupied)
        }
        return clamped(onScreen, in: tile, minimumSize: minimumSize)
    }

    private static func sameOrigin(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 1 && abs(lhs.minY - rhs.minY) < 1
    }

    /// The pixel width of a column that takes `share` of a working area `workingSpan` wide, as the strip lays it out.
    static func columnSpan(share: CGFloat, workingSpan: CGFloat, gap: CGFloat) -> CGFloat {
        (workingSpan - gap) * share - gap
    }

    /// When a window's minimum width is wider than the tile: the smallest of the screen's `widths` (shares, in
    /// ascending order) that fits it. Nil when the tile already fits, or when no width is wider than the current
    /// one; the widest width is used when even it is too narrow.
    static func widenedShare(
        minimumWidth: CGFloat,
        currentShare: CGFloat,
        widths: [CGFloat],
        workingSpan: CGFloat,
        gap: CGFloat
    ) -> CGFloat? {
        guard minimumWidth > columnSpan(share: currentShare, workingSpan: workingSpan, gap: gap) + 0.5 else {
            return nil
        }
        let wider = widths.sorted().filter { $0 > currentShare + 0.0001 }
        return wider.first { columnSpan(share: $0, workingSpan: workingSpan, gap: gap) + 0.5 >= minimumWidth }
            ?? wider.last
    }
}
