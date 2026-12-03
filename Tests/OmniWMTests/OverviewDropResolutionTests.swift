// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The drop resolver against a known strip, in layout coordinates (y up):
/// A (two rows) | B (one window) | T (tabbed, t1 shown) | desktop tile (f1), with a gap before each column and one
/// after the last.
@MainActor
final class OverviewDropResolutionTests: XCTestCase {
    private func handle(_ id: Int) -> WindowHandle {
        WindowHandle(id: WindowToken(pid: 4_921, windowId: id))
    }

    private lazy var a1 = handle(1)
    private lazy var a2 = handle(2)
    private lazy var b1 = handle(3)
    private lazy var t1 = handle(4)
    private lazy var t2 = handle(5)
    private lazy var f1 = handle(6)

    private lazy var scene = OverviewDropScene(
        ribbon: CGRect(x: 0, y: 0, width: 1_000, height: 400),
        columns: [
            .init(
                frame: CGRect(x: 20, y: 0, width: 200, height: 400),
                windows: [
                    .init(handle: a1, frame: CGRect(x: 20, y: 205, width: 200, height: 195)),
                    .init(handle: a2, frame: CGRect(x: 20, y: 0, width: 200, height: 195))
                ],
                members: [a1, a2]
            ),
            .init(
                frame: CGRect(x: 240, y: 0, width: 200, height: 400),
                windows: [.init(handle: b1, frame: CGRect(x: 240, y: 0, width: 200, height: 400))],
                members: [b1]
            ),
            .init(
                frame: CGRect(x: 460, y: 0, width: 200, height: 400),
                windows: [.init(handle: t1, frame: CGRect(x: 460, y: 0, width: 200, height: 400))],
                members: [t1, t2],
                isTabbed: true
            ),
            .init(
                frame: CGRect(x: 680, y: 0, width: 300, height: 400),
                windows: [.init(handle: f1, frame: CGRect(x: 700, y: 100, width: 100, height: 100))],
                members: [f1],
                isDesktopTile: true
            )
        ],
        gaps: [
            .init(frame: CGRect(x: 0, y: 0, width: 20, height: 400), before: a1),
            .init(frame: CGRect(x: 220, y: 0, width: 20, height: 400), before: b1),
            .init(frame: CGRect(x: 440, y: 0, width: 20, height: 400), before: t1),
            .init(frame: CGRect(x: 660, y: 0, width: 20, height: 400), before: f1),
            .init(frame: CGRect(x: 980, y: 0, width: 20, height: 400), before: nil)
        ]
    )

    private func dragging(_ handle: WindowHandle, tileSize: CGSize = CGSize(width: 100, height: 100))
        -> OverviewDraggedWindow
    {
        OverviewDraggedWindow(handle: handle, tileSize: tileSize, grab: CGPoint(x: 0.5, y: 0.5))
    }

    private func resolve(_ point: CGPoint, dragging handle: WindowHandle) -> NiriOverviewDrop? {
        OverviewDropResolver.resolve(at: point, dragging: dragging(handle), in: scene)
    }

    func testGapsMakeANewColumnBeforeTheColumnRightOfThem() {
        XCTAssertEqual(resolve(CGPoint(x: 10, y: 200), dragging: t2), .newColumn(before: a1.token))
        XCTAssertEqual(resolve(CGPoint(x: 230, y: 200), dragging: a1), .newColumn(before: b1.token))
        XCTAssertEqual(resolve(CGPoint(x: 670, y: 50), dragging: a1), .newColumn(before: f1.token))
        XCTAssertEqual(resolve(CGPoint(x: 990, y: 200), dragging: a1), .newColumn(before: nil))
    }

    func testUpperAndLowerHalvesJoinTheColumnAboveAndBelowTheWindow() {
        // Upper half of a1 is above it on screen: niri `.after` in this strip's order; lower half is `.before`.
        XCTAssertEqual(resolve(CGPoint(x: 100, y: 380), dragging: b1), .beside(target: a1.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 100, y: 210), dragging: b1), .beside(target: a1.token, position: .before))
        XCTAssertEqual(resolve(CGPoint(x: 100, y: 20), dragging: b1), .beside(target: a2.token, position: .before))
        // In the gap between rows the nearest row takes it.
        XCTAssertEqual(resolve(CGPoint(x: 100, y: 199), dragging: b1), .beside(target: a2.token, position: .after))
    }

    func testATabbedColumnTakesTheWindowAsATab() {
        XCTAssertEqual(resolve(CGPoint(x: 560, y: 100), dragging: a1), .beside(target: t1.token, position: .after))
        XCTAssertNil(resolve(CGPoint(x: 560, y: 100), dragging: t2))
    }

    func testTheDesktopTileFloatsTheWindowWhereItIsHeld() throws {
        guard case let .desktopTile(relative) = resolve(CGPoint(x: 830, y: 200), dragging: a1) else {
            return XCTFail("expected a desktop tile drop")
        }
        XCTAssertEqual(relative.minX, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.minY, 150.0 / 400, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.height, 0.25, accuracy: 0.0001)
    }

    func testTheDesktopTileKeepsTheWindowInsideIt() throws {
        let drop = OverviewDropResolver.resolve(
            at: CGPoint(x: 975, y: 395),
            dragging: dragging(b1, tileSize: CGSize(width: 200, height: 160)),
            in: scene
        )
        guard case let .desktopTile(relative) = drop else { return XCTFail("expected a desktop tile drop") }
        XCTAssertEqual(relative.maxX, 1, accuracy: 0.0001)
        XCTAssertEqual(relative.maxY, 1, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 200.0 / 300, accuracy: 0.0001)
    }

    func testAFloatingWindowLeavesTheTileForTheStrip() {
        XCTAssertEqual(resolve(CGPoint(x: 340, y: 300), dragging: f1), .beside(target: b1.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 450, y: 300), dragging: f1), .newColumn(before: t1.token))
        guard case .desktopTile = resolve(CGPoint(x: 900, y: 300), dragging: f1) else {
            return XCTFail("moving inside the tile places it again")
        }
    }

    func testBackWhereItCameFromChangesNothing() {
        // B is alone in its column: its own window and the gaps either side of it are its origin.
        XCTAssertNil(resolve(CGPoint(x: 340, y: 200), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 230, y: 200), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 450, y: 200), dragging: b1))
        // a1 shares its column, so the gap beside it does make a new column.
        XCTAssertEqual(resolve(CGPoint(x: 10, y: 200), dragging: a1), .newColumn(before: a1.token))
        XCTAssertNil(resolve(CGPoint(x: 100, y: 300), dragging: a1))
    }

    func testOutsideTheStripIsNoDrop() {
        XCTAssertNil(resolve(CGPoint(x: 500, y: 450), dragging: a1))
        XCTAssertNil(resolve(CGPoint(x: -5, y: 200), dragging: a1))
    }

    func testMovingInsideTheTileNeedsNoNewSolve() {
        let first = NiriOverviewDrop.desktopTile(relativeFrame: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        let second = NiriOverviewDrop.desktopTile(relativeFrame: CGRect(x: 0.5, y: 0.4, width: 0.2, height: 0.2))
        XCTAssertEqual(OverviewDragSession.solveKey(first), OverviewDragSession.solveKey(second))
        XCTAssertNotEqual(
            OverviewDragSession.solveKey(first),
            OverviewDragSession.solveKey(.newColumn(before: nil))
        )
        XCTAssertNil(OverviewDragSession.solveKey(nil))
    }
}
