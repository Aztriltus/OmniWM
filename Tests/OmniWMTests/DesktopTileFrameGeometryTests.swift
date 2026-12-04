// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class DesktopTileFrameGeometryTests: XCTestCase {
    private let border = DesktopTileFrameGeometry.borderWidth
    /// A laptop's working area with one third-width column at 6 pt gaps.
    private let laptopTile = CGRect(x: 6, y: 6, width: 482, height: 800)
    /// A 4K display's half-width column.
    private let wideTile = CGRect(x: 1_926, y: 6, width: 1_908, height: 2_148)

    private func assertEqual(
        _ lhs: CGRect?,
        _ rhs: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let lhs else { return XCTFail("nil rect", file: file, line: line) }
        XCTAssertEqual(lhs.minX, rhs.minX, accuracy: 0.0001, "minX", file: file, line: line)
        XCTAssertEqual(lhs.minY, rhs.minY, accuracy: 0.0001, "minY", file: file, line: line)
        XCTAssertEqual(lhs.width, rhs.width, accuracy: 0.0001, "width", file: file, line: line)
        XCTAssertEqual(lhs.height, rhs.height, accuracy: 0.0001, "height", file: file, line: line)
    }

    // MARK: Rectangles

    func testTheFrameFollowsTheTilesRectangleAndInsetsByTheGivenGap() {
        assertEqual(DesktopTileFrameGeometry.frameRect(tile: laptopTile), laptopTile)
        assertEqual(
            DesktopTileFrameGeometry.frameRect(tile: laptopTile, inset: 6),
            CGRect(x: 12, y: 12, width: 470, height: 788)
        )
        assertEqual(
            DesktopTileFrameGeometry.frameRect(tile: wideTile, inset: 6),
            CGRect(x: 1_932, y: 12, width: 1_896, height: 2_136)
        )
    }

    func testTheInnerRectangleIsTheFrameLessItsBorderOnEverySide() {
        assertEqual(
            DesktopTileFrameGeometry.innerRect(tile: laptopTile, inset: 6),
            CGRect(x: 12 + border, y: 12 + border, width: 470 - 2 * border, height: 788 - 2 * border)
        )
        assertEqual(
            DesktopTileFrameGeometry.innerRect(tile: wideTile, inset: 0),
            CGRect(x: 1_926 + border, y: 6 + border, width: 1_908 - 2 * border, height: 2_148 - 2 * border)
        )
    }

    func testAPanelHoldsTheFrameTheLineOutsideItAndTheEdgeGrabsBesideIt() {
        let frame = CGRect(x: 100, y: 50, width: 300, height: 200)

        assertEqual(DesktopTileFrameGeometry.panelRect(frame: frame), CGRect(x: 94, y: 49, width: 312, height: 202))
    }

    // MARK: Edge zones

    func testPressesWithinTheGrabEitherSideOfALineTakeThatEdgeOverTheFullHeight() {
        let frame = CGRect(x: 100, y: 50, width: 300, height: 200)
        let grab = DesktopTileFrameGeometry.edgeGrabWidth
        func zone(_ x: CGFloat, _ y: CGFloat = 150) -> DesktopTileFrameHitZone {
            DesktopTileFrameGeometry.hitZone(at: CGPoint(x: x, y: y), frame: frame)
        }

        XCTAssertEqual(zone(100), .leftEdge)
        XCTAssertEqual(zone(100 - grab), .leftEdge, "outside the line, in the gap")
        XCTAssertEqual(zone(100 + grab), .leftEdge, "inside the line")
        XCTAssertEqual(zone(400), .rightEdge)
        XCTAssertEqual(zone(400 + grab), .rightEdge)
        XCTAssertEqual(zone(400 - grab), .rightEdge)
        XCTAssertEqual(zone(100, 50), .leftEdge, "bottom corner")
        XCTAssertEqual(zone(400, 250), .rightEdge, "top corner")
        XCTAssertEqual(zone(400, 250 + DesktopTileFrameGeometry.outerLineWidth), .rightEdge, "on the outer line")
    }

    func testPastTheGrabAPressInsideSelectsAndOneOutsideIsNotTaken() {
        let frame = CGRect(x: 100, y: 50, width: 300, height: 200)
        let grab = DesktopTileFrameGeometry.edgeGrabWidth
        func zone(_ x: CGFloat, _ y: CGFloat = 150) -> DesktopTileFrameHitZone {
            DesktopTileFrameGeometry.hitZone(at: CGPoint(x: x, y: y), frame: frame)
        }

        XCTAssertEqual(zone(100 + grab + 1), .inside)
        XCTAssertEqual(zone(250), .inside)
        XCTAssertEqual(zone(400 - grab - 1), .inside)
        XCTAssertEqual(zone(100 - grab - 1), .outside)
        XCTAssertEqual(zone(400 + grab + 1), .outside)
        XCTAssertEqual(zone(100, 300), .outside, "above the frame")
        XCTAssertEqual(zone(400, 10), .outside, "below the frame")
        XCTAssertEqual(DesktopTileFrameGeometry.hitZone(at: CGPoint(x: 100, y: 150), frame: .null), .outside)
    }

    func testOnATileNarrowerThanBothGrabsThePressTakesTheNearerEdge() {
        let frame = CGRect(x: 100, y: 50, width: 8, height: 200)

        XCTAssertEqual(DesktopTileFrameGeometry.hitZone(at: CGPoint(x: 103, y: 100), frame: frame), .leftEdge)
        XCTAssertEqual(DesktopTileFrameGeometry.hitZone(at: CGPoint(x: 105, y: 100), frame: frame), .rightEdge)
    }

    func testAnEdgeZoneNamesItsEdgeAndTheOthersNone() {
        XCTAssertEqual(DesktopTileFrameHitZone.leftEdge.edge, .left)
        XCTAssertEqual(DesktopTileFrameHitZone.rightEdge.edge, .right)
        XCTAssertNil(DesktopTileFrameHitZone.inside.edge)
        XCTAssertNil(DesktopTileFrameHitZone.outside.edge)
    }

    // MARK: Width from the pointer

    func testTheRightEdgeWidensAsThePointerMovesRightAndTheLeftEdgeAsItMovesLeft() {
        func span(_ delta: CGFloat, leading: Bool) -> CGFloat {
            InteractiveResizeSpan.span(
                original: 500, pointerDelta: delta, fromLeadingEdge: leading, minimum: 300, maximum: 1_700
            )
        }

        XCTAssertEqual(span(120, leading: false), 620)
        XCTAssertEqual(span(-120, leading: false), 380)
        XCTAssertEqual(span(-120, leading: true), 620)
        XCTAssertEqual(span(120, leading: true), 380)
        XCTAssertEqual(span(0, leading: true), 500)
    }

    func testTheWidthStopsAtTheMinimumAndTheMaximum() {
        func span(_ delta: CGFloat, leading: Bool, maximum: CGFloat = 1_700) -> CGFloat {
            InteractiveResizeSpan.span(
                original: 500, pointerDelta: delta, fromLeadingEdge: leading, minimum: 300, maximum: maximum
            )
        }

        XCTAssertEqual(span(-400, leading: false), 300)
        XCTAssertEqual(span(400, leading: true), 300)
        XCTAssertEqual(span(5_000, leading: false), 1_700)
        XCTAssertEqual(span(-5_000, leading: true), 1_700)
        XCTAssertEqual(span(5_000, leading: false, maximum: 200), 300, "a maximum below the minimum gives the minimum")
    }

    func testATileTooSmallForAFrameHasNoFrameAndKeepsItsOwnRectangleToClampAgainst() {
        let tiny = CGRect(x: 0, y: 0, width: 2, height: 400)

        XCTAssertNil(DesktopTileFrameGeometry.frameRect(tile: tiny))
        XCTAssertNil(DesktopTileFrameGeometry.frameRect(tile: .null))
        XCTAssertNil(DesktopTileFrameGeometry.frameRect(tile: .zero))
        XCTAssertNil(DesktopTileFrameGeometry.frameRect(tile: laptopTile, inset: 300))
        assertEqual(DesktopTileFrameGeometry.innerRect(tile: tiny), tiny)
    }

    // MARK: Clamping against the inner rectangle

    private var inner: CGRect {
        DesktopTileFrameGeometry.innerRect(tile: wideTile)
    }

    func testAWindowInsideTheInnerRectangleIsLeftAlone() {
        let frame = CGRect(x: 2_000, y: 300, width: 500, height: 400)

        assertEqual(DesktopTileGeometry.clamped(frame, in: inner), frame)
    }

    func testAWindowOnTheBordersLineIsPulledOffIt() {
        // Flush with the tile's edge: it would sit on the frame's line.
        let frame = CGRect(x: wideTile.minX, y: wideTile.minY, width: 500, height: 400)

        assertEqual(
            DesktopTileGeometry.clamped(frame, in: inner),
            CGRect(x: wideTile.minX + border, y: wideTile.minY + border, width: 500, height: 400)
        )
    }

    func testAWindowOverhangingEachEdgeComesBackInsideAtItsSize() {
        let size = CGSize(width: 500, height: 400)
        let cases: [(CGRect, CGRect)] = [
            (CGRect(origin: CGPoint(x: inner.minX - 80, y: 300), size: size), CGRect(origin: CGPoint(x: inner.minX, y: 300), size: size)),
            (CGRect(origin: CGPoint(x: inner.maxX - 420, y: 300), size: size), CGRect(origin: CGPoint(x: inner.maxX - 500, y: 300), size: size)),
            (CGRect(origin: CGPoint(x: 2_000, y: inner.minY - 90), size: size), CGRect(origin: CGPoint(x: 2_000, y: inner.minY), size: size)),
            (CGRect(origin: CGPoint(x: 2_000, y: inner.maxY - 310), size: size), CGRect(origin: CGPoint(x: 2_000, y: inner.maxY - 400), size: size)),
        ]
        for (frame, expected) in cases {
            assertEqual(DesktopTileGeometry.clamped(frame, in: inner), expected)
        }
    }

    func testAWindowLargerThanTheInnerRectangleShrinksToIt() {
        let frame = CGRect(x: 1_800, y: -100, width: 3_000, height: 3_000)

        assertEqual(DesktopTileGeometry.clamped(frame, in: inner), inner)
    }

    func testAMinimumWiderThanTheInnerRectangleStartsAtItsLeftEdge() {
        let minimum = CGSize(width: inner.width + 1, height: 100)
        let frame = CGRect(x: 2_500, y: 300, width: 600, height: 400)

        let clamped = DesktopTileGeometry.clamped(frame, in: inner, minimumSize: minimum)

        XCTAssertEqual(clamped.minX, inner.minX, accuracy: 0.0001)
        XCTAssertEqual(clamped.width, minimum.width, accuracy: 0.0001)
    }

    func testAMinimumThatFitsTheTileButNotTheInnerRectangleWidensTheTileByTheBorders() {
        // Tile column 1,908 wide at share 0.5 of 3,840 less 6 pt gaps. A 1,908-wide minimum fits the column but not
        // the inside of its frame, so the tile steps to the next width.
        let widths: [CGFloat] = [1.0 / 3.0, 0.5, 2.0 / 3.0, 1]
        let span = DesktopTileGeometry.columnSpan(share: 0.5, workingSpan: 3_840, gap: 6)

        XCTAssertNil(DesktopTileGeometry.widenedShare(
            minimumWidth: span, currentShare: 0.5, widths: widths, workingSpan: 3_840, gap: 6
        ))
        XCTAssertEqual(
            DesktopTileGeometry.widenedShare(
                minimumWidth: span + 2 * border, currentShare: 0.5, widths: widths, workingSpan: 3_840, gap: 6
            ),
            2.0 / 3.0
        )
    }

    // MARK: Visibility

    func testTheFrameIsShownOnlyWhenNothingHidesIt() {
        XCTAssertTrue(DesktopTileFrameVisibility().isVisible)

        var cases: [(String, DesktopTileFrameVisibility)] = []
        var paused = DesktopTileFrameVisibility()
        paused.isTilingPaused = true
        cases.append(("paused", paused))
        var fullscreen = DesktopTileFrameVisibility()
        fullscreen.hasFullscreenWindow = true
        cases.append(("fullscreen window", fullscreen))
        var overview = DesktopTileFrameVisibility()
        overview.isOverviewOpen = true
        cases.append(("overview", overview))
        var covered = DesktopTileFrameVisibility()
        covered.isDisplayCoveredBySystemSpace = true
        cases.append(("lock screen or fullscreen space", covered))
        var parked = DesktopTileFrameVisibility()
        parked.isTileOffDisplay = true
        cases.append(("parked", parked))
        var otherDisplay = DesktopTileFrameVisibility()
        otherDisplay.isTiledDisplay = false
        cases.append(("other display", otherDisplay))

        for (name, visibility) in cases {
            XCTAssertFalse(visibility.isVisible, name)
        }
    }

    func testSeveralReasonsTogetherStillHideIt() {
        var visibility = DesktopTileFrameVisibility()
        visibility.isOverviewOpen = true
        visibility.isTileOffDisplay = true

        XCTAssertFalse(visibility.isVisible)
    }

    // MARK: Look

    func testTheLinesGetStrongerWithIncreaseContrastAndReduceTransparency() {
        let normal = DesktopTileFrameStyle.resolved(reduceTransparency: false, increaseContrast: false)
        let reduced = DesktopTileFrameStyle.resolved(reduceTransparency: true, increaseContrast: false)
        let contrast = DesktopTileFrameStyle.resolved(reduceTransparency: false, increaseContrast: true)

        XCTAssertEqual(normal, DesktopTileFrameStyle(lineOpacity: 0.28, outerLineOpacity: 0.2))
        XCTAssertGreaterThan(reduced.lineOpacity, normal.lineOpacity)
        XCTAssertGreaterThan(contrast.lineOpacity, reduced.lineOpacity)
        XCTAssertGreaterThan(contrast.outerLineOpacity, reduced.outerLineOpacity)
        XCTAssertEqual(
            DesktopTileFrameStyle.resolved(reduceTransparency: true, increaseContrast: true), contrast
        )
    }
}
