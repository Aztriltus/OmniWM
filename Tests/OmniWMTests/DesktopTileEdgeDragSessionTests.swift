// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// One drag on an edge of the desktop tile's frame as the frame's view runs it: the edge is fixed at the press, the
/// pointer is read in screen space, and every exit ends the drag once. Pure. The frame is the owner's MacBook tile at
/// one half: the first column, 859 points wide from the screen's left edge.
final class DesktopTileEdgeDragSessionTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 859, height: 1_133)
    private let primaryHeight: CGFloat = 1_133

    /// The event as AppKit hands it over after the panel has moved: its global location is right, its position in
    /// the panel was measured against where the panel was when the event was made.
    private func eventPoint(screenX: CGFloat, panelOriginThen: CGFloat, panelOriginNow: CGFloat) -> CGPoint {
        DesktopTileEdgeDragPointer.screenPoint(
            windowServerLocation: CGPoint(x: screenX, y: primaryHeight - 500),
            primaryScreenHeight: primaryHeight,
            locationInPanel: CGPoint(x: screenX - panelOriginThen, y: 500),
            panelOrigin: CGPoint(x: panelOriginNow, y: 0)
        )
    }

    // MARK: Pointer in screen space

    func testTheDeltaIsMeasuredOnScreenWhileThePanelMoves() throws {
        var session = DesktopTileEdgeDragSession()
        let pressX: CGFloat = 3
        XCTAssertEqual(
            session.press(atScreenPoint: eventPoint(screenX: pressX, panelOriginThen: 0, panelOriginNow: 0), screenFrame: frame),
            .began(.left, CGPoint(x: pressX, y: 500))
        )
        // A left-edge drag to the right: the panel's left side follows the edge, so by the time each event is read
        // the panel has already moved on by the last step.
        var panelOrigin: CGFloat = 0
        for screenX in stride(from: CGFloat(40), through: 400, by: 40) {
            let moved = panelOrigin + 40
            let point = eventPoint(screenX: screenX, panelOriginThen: panelOrigin, panelOriginNow: moved)
            panelOrigin = moved
            XCTAssertEqual(session.sample(atScreenPoint: point, buttonDown: true), .moved(point))
            XCTAssertEqual(try XCTUnwrap(session.horizontalDelta(toScreenPoint: point)), screenX - pressX, accuracy: 0.001)
        }
    }

    func testAnEventWithNoGlobalLocationFallsBackToThePanel() {
        let point = DesktopTileEdgeDragPointer.screenPoint(
            windowServerLocation: nil,
            primaryScreenHeight: primaryHeight,
            locationInPanel: CGPoint(x: 10, y: 20),
            panelOrigin: CGPoint(x: 100, y: 200)
        )
        XCTAssertEqual(point, CGPoint(x: 110, y: 220))
    }

    // MARK: The edge

    func testTheEdgeIsDecidedAtThePressAndNeverChanges() {
        var session = DesktopTileEdgeDragSession()
        XCTAssertEqual(session.press(atScreenPoint: CGPoint(x: 857, y: 500), screenFrame: frame), .began(.right, CGPoint(x: 857, y: 500)))
        // The pointer sweeps back across the whole tile, through the left edge's zone and off the screen's left.
        for x in stride(from: CGFloat(850), through: -50, by: -25) {
            let point = CGPoint(x: x, y: 500)
            XCTAssertEqual(session.sample(atScreenPoint: point, buttonDown: true), .moved(point))
            XCTAssertEqual(session.edge, .right, "at x \(x)")
        }
    }

    func testAPressOnTheLeftEdgeAtTheScreensEdgeGrabsTheLeftEdge() {
        var session = DesktopTileEdgeDragSession()
        XCTAssertEqual(session.press(atScreenPoint: CGPoint(x: 0, y: 500), screenFrame: frame), .began(.left, CGPoint(x: 0, y: 500)))
    }

    func testAPressInsideOrOutsideIsNoDrag() {
        var session = DesktopTileEdgeDragSession()
        XCTAssertNil(session.press(atScreenPoint: CGPoint(x: 400, y: 500), screenFrame: frame))
        XCTAssertNil(session.press(atScreenPoint: CGPoint(x: 1_000, y: 500), screenFrame: frame))
        XCTAssertFalse(session.isDragging)
        XCTAssertNil(session.sample(atScreenPoint: CGPoint(x: 500, y: 500), buttonDown: true))
    }

    func testASecondPressDuringADragStartsNothing() {
        var session = DesktopTileEdgeDragSession()
        _ = session.press(atScreenPoint: CGPoint(x: 857, y: 500), screenFrame: frame)
        XCTAssertNil(session.press(atScreenPoint: CGPoint(x: 2, y: 500), screenFrame: frame))
        XCTAssertEqual(session.edge, .right)
    }

    // MARK: Every exit

    private func dragging() -> DesktopTileEdgeDragSession {
        var session = DesktopTileEdgeDragSession()
        _ = session.press(atScreenPoint: CGPoint(x: 857, y: 500), screenFrame: frame)
        _ = session.sample(atScreenPoint: CGPoint(x: 950, y: 500), buttonDown: true)
        return session
    }

    func testReleaseEndsTheDragOnce() {
        var session = dragging()
        XCTAssertEqual(session.end(cancelled: false), .ended)
        XCTAssertFalse(session.isDragging)
        XCTAssertNil(session.end(cancelled: false))
        XCTAssertNil(session.end(cancelled: true))
    }

    /// Escape, and the frame hidden or removed while the drag is on (Overview opens, tiling pauses).
    func testEscapeOrAHiddenFrameCancelsTheDragOnce() {
        var session = dragging()
        XCTAssertEqual(session.end(cancelled: true), .cancelled)
        XCTAssertFalse(session.isDragging)
        XCTAssertNil(session.end(cancelled: true))
    }

    func testAButtonFoundUpEndsTheDragAsARelease() {
        var session = dragging()
        XCTAssertEqual(session.sample(atScreenPoint: CGPoint(x: 960, y: 500), buttonDown: false), .ended)
        XCTAssertFalse(session.isDragging)
        XCTAssertNil(session.sample(atScreenPoint: CGPoint(x: 960, y: 500), buttonDown: false))
        XCTAssertNil(session.end(cancelled: false))
    }
}
