// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class DesktopTileGeometryTests: XCTestCase {
    private let tile = CGRect(x: 1_000, y: 40, width: 800, height: 1_000)

    private func assertEqual(
        _ lhs: CGRect,
        _ rhs: CGRect,
        accuracy: CGFloat = 0.0001,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs.minX, rhs.minX, accuracy: accuracy, "minX", file: file, line: line)
        XCTAssertEqual(lhs.minY, rhs.minY, accuracy: accuracy, "minY", file: file, line: line)
        XCTAssertEqual(lhs.width, rhs.width, accuracy: accuracy, "width", file: file, line: line)
        XCTAssertEqual(lhs.height, rhs.height, accuracy: accuracy, "height", file: file, line: line)
    }

    func testAFrameSurvivesTheRoundTripThroughShares() {
        let frame = CGRect(x: 1_100, y: 240, width: 400, height: 500)

        let relative = DesktopTileGeometry.normalized(frame, in: tile)

        assertEqual(relative, CGRect(x: 0.125, y: 0.2, width: 0.5, height: 0.5))
        assertEqual(DesktopTileGeometry.denormalized(relative, in: tile), frame)
    }

    func testSharesFollowTheTileWhenItMovesAndWidens() {
        let relative = CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.4)
        let moved = tile.offsetBy(dx: -600, dy: 0)
        let widened = CGRect(x: tile.minX, y: tile.minY, width: 1_600, height: tile.height)

        assertEqual(DesktopTileGeometry.denormalized(relative, in: moved), CGRect(x: 600, y: 140, width: 400, height: 400))
        assertEqual(
            DesktopTileGeometry.denormalized(relative, in: widened),
            CGRect(x: 1_400, y: 140, width: 800, height: 400)
        )
    }

    func testAFrameInsideTheTileIsLeftAlone() {
        let frame = CGRect(x: 1_200, y: 300, width: 300, height: 200)

        assertEqual(DesktopTileGeometry.clamped(frame, in: tile), frame)
    }

    func testAFrameHangingOutIsPulledBackInsideAtItsSize() {
        let frame = CGRect(x: 1_700, y: -100, width: 300, height: 200)

        assertEqual(DesktopTileGeometry.clamped(frame, in: tile), CGRect(x: 1_500, y: 40, width: 300, height: 200))
    }

    func testAFrameLargerThanTheTileShrinksToTheTile() {
        let frame = CGRect(x: 900, y: 0, width: 1_200, height: 1_400)

        assertEqual(DesktopTileGeometry.clamped(frame, in: tile), tile)
    }

    func testShrinkingStopsAtTheWindowsMinimumSize() {
        let frame = CGRect(x: 900, y: 0, width: 1_200, height: 600)

        let clamped = DesktopTileGeometry.clamped(frame, in: tile, minimumSize: CGSize(width: 1_000, height: 100))

        // Wider than the tile at its minimum: starts at the tile's left edge; the height still fits and stays.
        assertEqual(clamped, CGRect(x: 1_000, y: 40, width: 1_000, height: 600))
    }

    func testAMinimumWiderThanTheTileWidensItToTheNarrowestScreenWidthThatFits() {
        let widths: [CGFloat] = [1.0 / 3.0, 0.5, 2.0 / 3.0, 1]
        // 1/3 of 3,000 less gaps is 984; 1/2 is 1,482.
        let widened = DesktopTileGeometry.widenedShare(
            minimumWidth: 1_200, currentShare: 1.0 / 3.0, widths: widths, workingSpan: 3_000, gap: 12
        )

        XCTAssertEqual(widened, 0.5)
        XCTAssertNil(DesktopTileGeometry.widenedShare(
            minimumWidth: 900, currentShare: 1.0 / 3.0, widths: widths, workingSpan: 3_000, gap: 12
        ))
        XCTAssertEqual(
            DesktopTileGeometry.widenedShare(
                minimumWidth: 5_000, currentShare: 1.0 / 3.0, widths: widths, workingSpan: 3_000, gap: 12
            ),
            1
        )
    }

    func testANewWindowIsCentredAtItsSize() {
        let placed = DesktopTileGeometry.placed(size: CGSize(width: 400, height: 300), in: tile)

        assertEqual(placed, CGRect(x: 1_200, y: 390, width: 400, height: 300))
    }

    func testANewWindowLargerThanTheTileIsShrunkToIt() {
        let placed = DesktopTileGeometry.placed(size: CGSize(width: 2_000, height: 300), in: tile)

        assertEqual(placed, CGRect(x: 1_000, y: 390, width: 800, height: 300))
    }

    func testANewWindowStepsPastWindowsAlreadyExactlyThere() {
        let size = CGSize(width: 400, height: 300)
        let first = DesktopTileGeometry.placed(size: size, in: tile)
        let second = DesktopTileGeometry.placed(size: size, in: tile, occupied: [first])
        let third = DesktopTileGeometry.placed(size: size, in: tile, occupied: [first, second])

        let step = DesktopTileGeometry.cascadeStep
        assertEqual(second, first.offsetBy(dx: step, dy: -step))
        assertEqual(third, first.offsetBy(dx: 2 * step, dy: -2 * step))
        // A window elsewhere does not push it.
        assertEqual(
            DesktopTileGeometry.placed(size: size, in: tile, occupied: [first.offsetBy(dx: 5, dy: 0)]),
            first
        )
    }

    func testCascadingStopsInTheTilesCorner() {
        let size = tile.size
        let first = DesktopTileGeometry.placed(size: size, in: tile)

        assertEqual(DesktopTileGeometry.placed(size: size, in: tile, occupied: [first]), tile)
    }
}
