// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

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
}
