// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// Where a floating window sits inside the desktop tile. A window's place is kept relative to the tile's top-left
/// corner, in points (`relative` / `absolute`): its on-screen frame is always the tile's rectangle plus that, so it
/// moves rigidly with the tile and comes back to exactly the same place. Pure: no engine, no windows.
enum DesktopTileGeometry {
    /// How far a new window steps from one already sitting exactly where it would land.
    static let cascadeStep: CGFloat = 28

    /// `frame` relative to `tile`'s top-left corner (AppKit coordinates, y up): `minX` is the distance from the
    /// tile's left edge to the window's, `minY` the distance from the tile's top down to the window's top, and the
    /// size is the window's own, in points.
    static func relative(_ frame: CGRect, in tile: CGRect) -> CGRect {
        CGRect(x: frame.minX - tile.minX, y: tile.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The on-screen frame that `relative` describes in `tile`. Exact: the same tile always gives the same frame.
    static func absolute(_ relative: CGRect, in tile: CGRect) -> CGRect {
        CGRect(
            x: tile.minX + relative.minX,
            y: tile.maxY - relative.minY - relative.height,
            width: relative.width,
            height: relative.height
        )
    }

    /// `relative` checked against a tile of `tile`'s size: pulled inside the frame's inner rectangle when it would
    /// fall outside. Run only when a relative frame is (re)computed or the tile's size changes, never per frame of
    /// an animation.
    static func revalidated(_ relative: CGRect, in tile: CGRect, minimumSize: CGSize = .zero) -> CGRect {
        let inner = DesktopTileFrameGeometry.innerRect(tile: tile)
        return Self.relative(clamped(absolute(relative, in: tile), in: inner, minimumSize: minimumSize), in: tile)
    }

    /// `relative` with a new size and the same top-left corner (an app that resized its own window).
    static func resized(_ relative: CGRect, to size: CGSize) -> CGRect {
        CGRect(origin: relative.origin, size: size)
    }

    /// `frame` as shares of `tile`: 0 is the tile's minimum edge, 1 its maximum edge, on each axis. Used for
    /// Overview's scaled cards; the engine stores `relative` frames.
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

    /// The frame of a window in the tile, as one layout pass derives it: the tile's rectangle as drawn now plus the
    /// stored relative frame. No clamp, so a strip that scrolls away and back returns every window to the
    /// identical frame.
    static func derived(_ relative: CGRect, in renderedTile: CGRect, scale: CGFloat) -> CGRect {
        absolute(relative, in: renderedTile).roundedToPhysicalPixels(scale: scale)
    }

    /// Where a window in the tile goes this pass. Its frame is derived from the tile's rectangle as drawn (never a
    /// tucked or parked stand-in for it) and written while any of it lies across `screen`'s horizontal span, so it
    /// slides with the tile exactly as a tiled window slides with its column. Once the derived frame has left that
    /// span it is parked like a tiled window in an off-screen column: on the side it left by, with the same sliver
    /// inside the edge, at its own size and height. The switch happens the moment the derived frame clears the edge,
    /// so the parked frame is at most the sliver away from the last derived one and the window never jumps.
    /// `screen` is the rectangle parking measures its edges against (the display's visible frame).
    static func placement(
        _ relative: CGRect,
        in renderedTile: CGRect,
        screen: CGRect,
        scale: CGFloat
    ) -> DesktopTileMemberPlacement {
        let frame = derived(relative, in: renderedTile, scale: scale)
        if frame.maxX > screen.minX, frame.minX < screen.maxX { return .onScreen(frame) }
        let sliver = HiddenWindowPlacementResolver.edgeSliver
        if frame.maxX <= screen.minX {
            return .parked(frame.offsetBy(dx: screen.minX + sliver - frame.maxX, dy: 0), side: .left)
        }
        return .parked(frame.offsetBy(dx: screen.maxX - sliver - frame.minX, dy: 0), side: .right)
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

/// Where a window in the desktop tile goes in one layout pass (`DesktopTileGeometry.placement`).
enum DesktopTileMemberPlacement: Equatable {
    /// Some of its derived frame is on screen: write that frame.
    case onScreen(CGRect)
    /// Its derived frame is wholly past `side`: park it there, as a tiled window in an off-screen column is parked.
    /// The frame is where that parking puts it on a single display.
    case parked(CGRect, side: HideSide)

    /// The frame the window is left at this pass.
    var frame: CGRect {
        switch self {
        case let .onScreen(frame), let .parked(frame, _): frame
        }
    }

    var parkedSide: HideSide? {
        switch self {
        case .onScreen: nil
        case let .parked(_, side): side
        }
    }
}

/// What an Accessibility frame change of a desktop-tile window may do. A member's place is only ever changed by a
/// pointer drag (settled on release) or by the app resizing its own window; every other observed frame is either an
/// echo of a frame this app wrote or a move nobody asked for, and the window is put back where the tile says.
enum DesktopTileMemberObservation: Equatable {
    /// Nothing to do: an echo of our own write, a write still in flight, a pointer still down, or the strip moving.
    case ignore
    /// The window is somewhere the tile does not put it and its size is ours: write the derived frame again.
    case reassert
    /// The app changed the window's size on its own: keep the top-left corner and take this size.
    case resize(CGSize)

    static func decide(
        observed: CGRect,
        storedSize: CGSize,
        disposition: AXFrameObservationDisposition,
        isPointerHeld: Bool,
        isStripMoving: Bool
    ) -> DesktopTileMemberObservation {
        if isPointerHeld || isStripMoving { return .ignore }
        switch disposition {
        case .pendingWrite, .matchesOwnFrame:
            return .ignore
        case .invalidatesAppliedFrame, .external:
            break
        }
        let tolerance = FrameTolerance.frameWrite
        if abs(observed.width - storedSize.width) > tolerance || abs(observed.height - storedSize.height) > tolerance {
            return .resize(observed.size)
        }
        return .reassert
    }
}
