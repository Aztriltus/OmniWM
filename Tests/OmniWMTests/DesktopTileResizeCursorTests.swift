// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// When the desktop tile's frame shows the horizontal resize cursor. Pure.
final class DesktopTileResizeCursorTests: XCTestCase {
    private func shows(zone: Bool, under: Bool = true, dragging: Bool = false, shown: Bool = true) -> Bool {
        DesktopTileResizeCursor.shows(
            pointerInEdgeZone: zone, frameUnderPointer: under, dragging: dragging, frameShown: shown
        )
    }

    func testShownOverAnEdgeZoneAndNowhereElse() {
        XCTAssertTrue(shows(zone: true))
        XCTAssertFalse(shows(zone: false))
    }

    func testAnotherWindowOverTheEdgeKeepsItsOwnCursor() {
        XCTAssertFalse(shows(zone: true, under: false))
    }

    func testADragKeepsItWhereverThePointerGoes() {
        XCTAssertTrue(shows(zone: false, under: false, dragging: true))
    }

    /// Overview open, tiling paused or the tile off the display: the frame is hidden, so the cursor is never left
    /// as a resize cursor, not even by a drag that was on.
    func testNeverWhileTheFrameIsHidden() {
        XCTAssertFalse(shows(zone: true, shown: false))
        XCTAssertFalse(shows(zone: true, dragging: true, shown: false))
    }

    // MARK: The window above the point

    func testTheEventsReportedWindowDecidesWithoutAQuery() {
        var queried = false
        let query: () -> Int? = { queried = true; return 42 }
        XCTAssertTrue(DesktopTileResizeCursor.frameUnderPointer(reported: 42, panelWindowNumber: 42, query: query))
        XCTAssertFalse(DesktopTileResizeCursor.frameUnderPointer(reported: 77, panelWindowNumber: 42, query: query))
        XCTAssertFalse(queried)
    }

    func testWithNoReportedWindowTheWindowServerIsAsked() {
        XCTAssertTrue(DesktopTileResizeCursor.frameUnderPointer(reported: nil, panelWindowNumber: 42) { 42 })
        XCTAssertTrue(DesktopTileResizeCursor.frameUnderPointer(reported: 0, panelWindowNumber: 42) { 42 })
        // Another app's window lies over the edge there.
        XCTAssertFalse(DesktopTileResizeCursor.frameUnderPointer(reported: nil, panelWindowNumber: 42) { 77 })
    }

    func testNoAnswerOrNoPanelKeepsTheArrow() {
        XCTAssertFalse(DesktopTileResizeCursor.frameUnderPointer(reported: nil, panelWindowNumber: 42) { nil })
        XCTAssertFalse(DesktopTileResizeCursor.frameUnderPointer(reported: nil, panelWindowNumber: 0) { 0 })
    }

    // MARK: Ownership

    func testTheResizeCursorIsAssertedOnEverySightingAndTheArrowPutBackOnce() {
        var owner = DesktopTileResizeCursorOwnership()
        XCTAssertEqual(owner.update(shows: false, at: 0), .none, "never owned: the arrow is not touched")
        XCTAssertEqual(owner.update(shows: true, at: 1), .assertResize)
        XCTAssertEqual(owner.update(shows: true, at: 1.1), .assertResize)
        XCTAssertTrue(owner.ownsCursor)
        XCTAssertEqual(owner.update(shows: false, at: 1.2), .restoreArrow)
        XCTAssertEqual(owner.update(shows: false, at: 1.3), .none)
        XCTAssertFalse(owner.ownsCursor)
    }

    func testTheSafetyPutsTheArrowBackTwoSecondsAfterTheLastSighting() {
        var owner = DesktopTileResizeCursorOwnership()
        _ = owner.update(shows: true, at: 10)
        XCTAssertFalse(owner.isSafetyCheckDue(at: 11.9))
        XCTAssertEqual(owner.checkSafety(at: 11.9, showsNow: false), .none, "not due yet")
        XCTAssertTrue(owner.ownsCursor)
        XCTAssertEqual(owner.checkSafety(at: 12, showsNow: false), .restoreArrow)
        XCTAssertFalse(owner.ownsCursor)
        XCTAssertFalse(owner.isSafetyCheckDue(at: 100), "nothing owned, nothing to restore")
    }

    func testTheSafetyKeepsTheCursorWhileThePointerStillRestsOnTheEdge() {
        var owner = DesktopTileResizeCursorOwnership()
        _ = owner.update(shows: true, at: 0)
        XCTAssertEqual(owner.checkSafety(at: 2.5, showsNow: true), .assertResize)
        XCTAssertFalse(owner.isSafetyCheckDue(at: 4), "the check counts as a sighting")
        XCTAssertEqual(owner.checkSafety(at: 4.5, showsNow: false), .restoreArrow)
    }

    func testASightingPostponesTheSafety() {
        var owner = DesktopTileResizeCursorOwnership()
        _ = owner.update(shows: true, at: 0)
        _ = owner.update(shows: true, at: 1.5)
        XCTAssertEqual(owner.checkSafety(at: 3, showsNow: false), .none)
        XCTAssertEqual(owner.checkSafety(at: 3.5, showsNow: false), .restoreArrow)
    }

    // MARK: Hover highlight

    func testTheHoveredEdgeIsHighlightedOnlyWithTheFrameUnderThePointer() {
        XCTAssertEqual(
            DesktopTileResizeCursor.highlightedEdge(
                hovered: .left, frameUnderPointer: true, dragging: nil, frameShown: true
            ),
            .left
        )
        XCTAssertNil(DesktopTileResizeCursor.highlightedEdge(
            hovered: .left, frameUnderPointer: false, dragging: nil, frameShown: true
        ))
        XCTAssertNil(DesktopTileResizeCursor.highlightedEdge(
            hovered: nil, frameUnderPointer: true, dragging: nil, frameShown: true
        ))
    }

    func testADragHighlightsTheDraggedEdgeWhereverThePointerGoes() {
        XCTAssertEqual(
            DesktopTileResizeCursor.highlightedEdge(
                hovered: nil, frameUnderPointer: false, dragging: .right, frameShown: true
            ),
            .right
        )
        XCTAssertEqual(
            DesktopTileResizeCursor.highlightedEdge(
                hovered: .left, frameUnderPointer: true, dragging: .right, frameShown: true
            ),
            .right
        )
    }

    func testAHiddenFrameHighlightsNothing() {
        XCTAssertNil(DesktopTileResizeCursor.highlightedEdge(
            hovered: .left, frameUnderPointer: true, dragging: .left, frameShown: false
        ))
    }

    func testTheHighlightIsTheSidesStraightRunInsideTheTile() {
        let frame = CGRect(x: 100, y: 50, width: 400, height: 300)
        let width = DesktopTileFrameEdgeHighlightStyle.lineWidth
        let radius = DesktopTileFrameGeometry.cornerRadius
        let (leftStart, leftEnd) = DesktopTileFrameEdgeHighlightStyle.segment(edge: .left, frame: frame)
        XCTAssertEqual(leftStart, CGPoint(x: 100 + width / 2, y: 50 + radius))
        XCTAssertEqual(leftEnd, CGPoint(x: 100 + width / 2, y: 350 - radius))
        let (rightStart, _) = DesktopTileFrameEdgeHighlightStyle.segment(edge: .right, frame: frame)
        XCTAssertEqual(rightStart.x, 500 - width / 2)
        XCTAssertEqual(width, 3)
    }

    // MARK: Zones from screen points

    /// The primary display is 1512 x 982. An external 2560 x 1440 display sits to its left with its top 200 pt
    /// above the primary's: AppKit origin (-2560, -258), window-server origin (-2560, -200).
    private let primaryHeight: CGFloat = 982
    private let externalTile = CGRect(x: -2554, y: -252, width: 1268, height: 1428)

    func testAWindowServerPointIsFlippedAgainstThePrimaryDisplay() {
        XCTAssertEqual(
            DesktopTileFrameGeometry.appKitPoint(fromWindowServer: CGPoint(x: 10, y: 0), primaryScreenHeight: 982),
            CGPoint(x: 10, y: 982)
        )
        // The external display's top-left corner.
        XCTAssertEqual(
            DesktopTileFrameGeometry.appKitPoint(
                fromWindowServer: CGPoint(x: -2560, y: -200), primaryScreenHeight: primaryHeight
            ),
            CGPoint(x: -2560, y: 1182)
        )
    }

    func testEdgeZonesOnADisplayWithANegativeOrigin() {
        func edge(quartzX x: CGFloat, quartzY y: CGFloat) -> DesktopTileFrameEdge? {
            let point = DesktopTileFrameGeometry.appKitPoint(
                fromWindowServer: CGPoint(x: x, y: y), primaryScreenHeight: primaryHeight
            )
            return DesktopTileFrameGeometry.edge(atScreenPoint: point, screenFrame: externalTile)
        }
        // The tile's top in window-server space: 982 - (-252 + 1428) = -194; its bottom: 982 + 252 = 1234.
        XCTAssertEqual(edge(quartzX: -2554, quartzY: 500), .left)
        XCTAssertEqual(edge(quartzX: -2559, quartzY: -190), .left, "in the gap, near the top")
        XCTAssertEqual(edge(quartzX: -1286 + 5, quartzY: 1230), .right, "in the gap, near the bottom")
        XCTAssertNil(edge(quartzX: -2000, quartzY: 500), "inside the tile")
        XCTAssertNil(edge(quartzX: -2554, quartzY: -200), "above the frame")
        XCTAssertNil(edge(quartzX: -2554, quartzY: 1240), "below the frame")
        XCTAssertNil(edge(quartzX: -2554 - 7, quartzY: 500), "past the grab")
    }
}
