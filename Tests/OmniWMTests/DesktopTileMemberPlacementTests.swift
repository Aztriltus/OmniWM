// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// A floating window in the desktop tile leaves and re-enters the screen with the tile, pixel-locked to it, and is
/// parked like a tiled window only once its own frame is wholly off screen.
final class DesktopTileMemberPlacementTests: XCTestCase {
    /// The owner's MacBook display, in points.
    private let screen = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let scale: CGFloat = 2
    private let sliver = HiddenWindowPlacementResolver.edgeSliver
    /// About two thirds of the screen wide, as in the owner's recording.
    private let tileSize = CGSize(width: 1_157, height: 1_101)
    /// System Settings: 715 x 600, somewhere inside the tile.
    private let settings = CGRect(x: 60, y: 80, width: 715, height: 600)

    private func tile(at minX: CGFloat, size: CGSize? = nil) -> CGRect {
        CGRect(origin: CGPoint(x: minX, y: 16), size: size ?? tileSize)
    }

    private func visibleWidth(_ frame: CGRect) -> CGFloat {
        max(0, min(frame.maxX, screen.maxX) - max(frame.minX, screen.minX))
    }

    /// Tile origins for a scroll from `start` to `end` and back again, in uneven steps no larger than `step`.
    private func scroll(from start: CGFloat, to end: CGFloat, step: CGFloat) -> [CGFloat] {
        var origins: [CGFloat] = []
        var x = start
        var index = 0
        let direction: CGFloat = end >= start ? 1 : -1
        while (end - x) * direction > 0 {
            origins.append(x)
            // Uneven, so no tick lands on the same pixel grid as the edge by construction.
            x += direction * step * (0.55 + 0.45 * CGFloat((index * 7) % 10) / 9)
            index += 1
        }
        origins.append(end)
        return origins + origins.reversed().dropFirst()
    }

    /// The properties every scroll must keep, tick by tick.
    private func assertScroll(
        place: CGRect,
        origins: [CGFloat],
        tileSize: CGSize? = nil,
        exitSide: HideSide,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let stored = place
        var previous: (frame: CGRect, tile: CGRect, visible: Bool)?
        var sawParked = false
        var sawOnScreen = false
        for origin in origins {
            let rect = tile(at: origin, size: tileSize)
            let placed = DesktopTileGeometry.placement(place, in: rect, screen: screen, scale: scale)
            let derived = DesktopTileGeometry.derived(place, in: rect, scale: scale)
            let frame = placed.frame
            XCTAssertEqual(frame.size, place.size, "never resized", file: file, line: line)
            XCTAssertEqual(frame.minY, derived.minY, "only slides sideways", file: file, line: line)
            switch placed {
            case .onScreen:
                sawOnScreen = true
                // Pixel-locked to the tile: exactly the tile's rectangle plus the stored place.
                XCTAssertEqual(frame, derived, "at tile \(origin)", file: file, line: line)
                XCTAssertGreaterThan(visibleWidth(derived), 0, "at tile \(origin)", file: file, line: line)
            case let .parked(_, side):
                sawParked = true
                // Only once wholly off screen, on the side it left by, with no more showing than a tiled window.
                XCTAssertEqual(visibleWidth(derived), 0, "parked while visible at tile \(origin)", file: file, line: line)
                XCTAssertEqual(side, exitSide, file: file, line: line)
                XCTAssertLessThanOrEqual(visibleWidth(frame), sliver, "at tile \(origin)", file: file, line: line)
            }
            if let previous, previous.visible || visibleWidth(derived) > 0 {
                // No jump: the window moves no further between two ticks than the tile does (one pixel of rounding).
                let tileStep = abs(rect.minX - previous.tile.minX)
                let jump = abs(frame.minX - previous.frame.minX)
                XCTAssertLessThanOrEqual(
                    jump, tileStep + 1 / scale, "jump at tile \(origin) from \(previous.tile.minX)",
                    file: file, line: line
                )
            }
            previous = (frame, rect, visibleWidth(derived) > 0)
        }
        XCTAssertTrue(sawOnScreen, "the scroll never showed the window", file: file, line: line)
        XCTAssertTrue(sawParked, "the scroll never took the window off screen", file: file, line: line)
        XCTAssertEqual(place, stored, file: file, line: line)
    }

    func testLeavingToTheLeftAndComingBack() {
        // From fully on screen to well past the edge (the tile wholly off) and back.
        assertScroll(place: settings, origins: scroll(from: 0, to: -2_600, step: 9), exitSide: .left)
    }

    func testLeavingToTheRightAndComingBack() {
        assertScroll(place: settings, origins: scroll(from: 0, to: 2_600, step: 9), exitSide: .right)
    }

    func testFastScrollsKeepTheSameRules() {
        assertScroll(place: settings, origins: scroll(from: 300, to: -3_000, step: 140), exitSide: .left)
        assertScroll(place: settings, origins: scroll(from: -200, to: 2_900, step: 140), exitSide: .right)
    }

    func testAWindowAtTheTilesFarEdge() {
        let border = DesktopTileFrameGeometry.borderWidth
        let flushRight = CGRect(
            x: tileSize.width - border - 715, y: tileSize.height - border - 600, width: 715, height: 600
        )
        assertScroll(place: flushRight, origins: scroll(from: 0, to: -2_600, step: 9), exitSide: .left)
        assertScroll(place: flushRight, origins: scroll(from: 0, to: 2_600, step: 9), exitSide: .right)
        let flushLeft = CGRect(x: border, y: border, width: 715, height: 600)
        assertScroll(place: flushLeft, origins: scroll(from: 0, to: -2_600, step: 9), exitSide: .left)
        assertScroll(place: flushLeft, origins: scroll(from: 0, to: 2_600, step: 9), exitSide: .right)
    }

    func testAWindowWiderThanTheScreen() {
        let wideTile = CGSize(width: 1_736, height: 1_101)
        // Overhangs the tile's right edge: wider than the screen at its minimum.
        let wide = CGRect(x: 0, y: 0, width: 2_100, height: 700)
        assertScroll(
            place: wide, origins: scroll(from: 0, to: -4_500, step: 11), tileSize: wideTile, exitSide: .left
        )
        assertScroll(
            place: wide, origins: scroll(from: -400, to: 2_400, step: 11), tileSize: wideTile, exitSide: .right
        )
        // Spanning the whole screen it is on screen, not parked to either side.
        let spanning = DesktopTileGeometry.placement(wide, in: tile(at: -200, size: wideTile), screen: screen, scale: 2)
        XCTAssertNil(spanning.parkedSide)
    }

    func testTheWindowIsOnScreenWhileTheTileIsPartlyOnScreenOnlyIfItsOwnFrameIs() {
        // The tile's right 210 points are on screen; System Settings, near its left, is not.
        let rect = tile(at: 210 - tileSize.width)
        XCTAssertGreaterThan(visibleWidth(rect), 0)
        let placed = DesktopTileGeometry.placement(settings, in: rect, screen: screen, scale: scale)
        XCTAssertEqual(placed.parkedSide, .left)
        XCTAssertEqual(placed.frame.maxX, screen.minX + sliver)

        // A few points further on, its right edge crosses into view and it is drawn exactly where the tile puts it.
        let later = tile(at: rect.minX + 400)
        let shown = DesktopTileGeometry.placement(settings, in: later, screen: screen, scale: scale)
        XCTAssertEqual(shown, .onScreen(DesktopTileGeometry.derived(settings, in: later, scale: scale)))
        XCTAssertEqual(shown.frame.maxX, later.minX + settings.maxX)
    }

    func testParkingMeasuresFromTheScreensEdgesWhereverTheyAre() {
        // A display to the right of the main one, with the Dock on its left.
        let display = CGRect(x: 1_736, y: 0, width: 1_920, height: 1_080)
        let visible = CGRect(x: 1_800, y: 0, width: 1_856, height: 1_055)
        let rect = CGRect(x: visible.minX - 900, y: 0, width: 1_200, height: 1_055)
        let placed = DesktopTileGeometry.placement(settings, in: rect, screen: visible, scale: 1)
        XCTAssertEqual(placed.parkedSide, .left)
        XCTAssertEqual(placed.frame.maxX, visible.minX + sliver)
        XCTAssertTrue(placed.frame.intersects(display))
    }
}
