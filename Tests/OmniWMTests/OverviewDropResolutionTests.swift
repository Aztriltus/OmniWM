// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The drop resolver against a fitted strip on two lines, in layout coordinates (y up), inside a 1000 x 600 screen:
///
///     line 0 (y 300...500):   A (a1 over a2)   B (b1)   T (tabbed, t1 shown, t2 hidden)
///     line 1 (y 60...260):    desktop tile (f1)   C (c1)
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
    private lazy var c1 = handle(7)

    private lazy var scene = OverviewDropScene(
        bounds: CGRect(x: 0, y: 0, width: 1_000, height: 600),
        columns: [
            .init(
                frame: CGRect(x: 100, y: 300, width: 200, height: 200),
                windows: [
                    .init(handle: a1, frame: CGRect(x: 100, y: 405, width: 200, height: 95)),
                    .init(handle: a2, frame: CGRect(x: 100, y: 300, width: 200, height: 95))
                ],
                members: [a1, a2]
            ),
            .init(
                frame: CGRect(x: 324, y: 300, width: 200, height: 200),
                windows: [.init(handle: b1, frame: CGRect(x: 324, y: 300, width: 200, height: 200))],
                members: [b1]
            ),
            .init(
                frame: CGRect(x: 548, y: 300, width: 200, height: 200),
                windows: [.init(handle: t1, frame: CGRect(x: 548, y: 300, width: 200, height: 200))],
                members: [t1, t2],
                isTabbed: true
            ),
            .init(
                frame: CGRect(x: 200, y: 60, width: 300, height: 200),
                windows: [.init(handle: f1, frame: CGRect(x: 220, y: 100, width: 100, height: 100))],
                members: [f1],
                isDesktopTile: true,
                line: 1
            ),
            .init(
                frame: CGRect(x: 524, y: 60, width: 200, height: 200),
                windows: [.init(handle: c1, frame: CGRect(x: 524, y: 60, width: 200, height: 200))],
                members: [c1],
                line: 1
            )
        ],
        lineFrames: [
            CGRect(x: 0, y: 300, width: 1_000, height: 200),
            CGRect(x: 0, y: 60, width: 1_000, height: 200)
        ]
    )

    private func dragging(_ handle: WindowHandle, tileSize: CGSize = CGSize(width: 100, height: 100))
        -> OverviewDraggedWindow
    {
        OverviewDraggedWindow(handle: handle, tileSize: tileSize, grab: CGPoint(x: 0.5, y: 0.5))
    }

    private func resolve(
        _ point: CGPoint,
        dragging handle: WindowHandle,
        previous: OverviewDropZone? = nil
    ) -> NiriOverviewDrop? {
        OverviewDropResolver.resolve(at: point, dragging: dragging(handle), in: scene, previous: previous)?.drop
    }

    private func zone(_ point: CGPoint, previous: OverviewDropZone? = nil) -> OverviewDropZone? {
        OverviewDropResolver.zone(at: point, in: scene, previous: previous)
    }

    func testTheSidesOfAColumnMakeANewColumnOnThatSide() {
        XCTAssertEqual(resolve(CGPoint(x: 130, y: 400), dragging: c1), .newColumn(before: a1.token))
        XCTAssertEqual(resolve(CGPoint(x: 270, y: 400), dragging: c1), .newColumn(before: b1.token))
        XCTAssertEqual(resolve(CGPoint(x: 560, y: 400), dragging: c1), .newColumn(before: t1.token))
        // Right of the tabbed column, at the end of its line: before the next column in strip order.
        XCTAssertEqual(resolve(CGPoint(x: 740, y: 400), dragging: c1), .newColumn(before: f1.token))
        // Right of the last column of the strip: the end.
        XCTAssertEqual(resolve(CGPoint(x: 700, y: 150), dragging: a1), .newColumn(before: nil))
        // The sides reach up and down the whole line, not only the card.
        XCTAssertEqual(resolve(CGPoint(x: 130, y: 590), dragging: c1), .newColumn(before: a1.token))
    }

    /// 30% of the width is the side; just past it is the middle.
    func testTheSideZoneIsThirtyPercentOfTheColumn() {
        XCTAssertEqual(zone(CGPoint(x: 100 + 200 * 0.29, y: 420)), .columnSide(column: 0, after: false))
        XCTAssertEqual(zone(CGPoint(x: 100 + 200 * 0.31, y: 420)), .row(column: 0, window: a1, above: false))
        XCTAssertEqual(zone(CGPoint(x: 100 + 200 * 0.69, y: 420)), .row(column: 0, window: a1, above: false))
        XCTAssertEqual(zone(CGPoint(x: 100 + 200 * 0.71, y: 420)), .columnSide(column: 0, after: true))
    }

    func testTheMiddleStacksAboveOrBelowTheWindowUnderThePointer() {
        // Upper half of a1 is above it on screen: niri `.after` in this strip's order; lower half is `.before`.
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 480), dragging: c1), .beside(target: a1.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 420), dragging: c1), .beside(target: a1.token, position: .before))
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 380), dragging: c1), .beside(target: a2.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 310), dragging: c1), .beside(target: a2.token, position: .before))
        // Above and below the card, inside its line, the nearest row takes it.
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 560), dragging: c1), .beside(target: a1.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 200, y: 290), dragging: c1), .beside(target: a2.token, position: .before))
    }

    func testTheMiddleOfATabbedColumnTakesTheWindowAsATab() {
        XCTAssertEqual(resolve(CGPoint(x: 648, y: 400), dragging: a1), .beside(target: t1.token, position: .after))
        XCTAssertNil(resolve(CGPoint(x: 648, y: 400), dragging: t2))
    }

    func testGapsAndLineEndsMakeANewColumnThere() {
        XCTAssertEqual(resolve(CGPoint(x: 312, y: 400), dragging: c1), .newColumn(before: b1.token))
        XCTAssertEqual(resolve(CGPoint(x: 50, y: 400), dragging: c1), .newColumn(before: a1.token))
        // The empty end of the first line and the start of the second are the same place in the strip.
        XCTAssertEqual(resolve(CGPoint(x: 900, y: 400), dragging: c1), .newColumn(before: f1.token))
        XCTAssertEqual(resolve(CGPoint(x: 100, y: 150), dragging: c1), .newColumn(before: f1.token))
        XCTAssertEqual(resolve(CGPoint(x: 900, y: 150), dragging: a1), .newColumn(before: nil))
        // Between the lines, each line owns half the space.
        XCTAssertEqual(zone(CGPoint(x: 900, y: 285)), .between(line: 0, insertBefore: 3))
        XCTAssertEqual(zone(CGPoint(x: 900, y: 275)), .between(line: 1, insertBefore: 5))
    }

    func testBelowTheLastLineIsTheEndOfTheStrip() {
        XCTAssertEqual(zone(CGPoint(x: 500, y: 20)), .end)
        XCTAssertEqual(resolve(CGPoint(x: 500, y: 20), dragging: a1), .newColumn(before: nil))
        XCTAssertEqual(resolve(CGPoint(x: 150, y: 5), dragging: b1), .newColumn(before: nil))
    }

    func testTheDesktopTileFloatsTheWindowWhereItIsHeld() throws {
        guard case let .desktopTile(relative) = resolve(CGPoint(x: 350, y: 160), dragging: a1) else {
            return XCTFail("expected a desktop tile drop")
        }
        XCTAssertEqual(relative.minX, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.minY, 50.0 / 200, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.height, 0.5, accuracy: 0.0001)
    }

    func testTheDesktopTileKeepsTheWindowInsideIt() throws {
        let drop = OverviewDropResolver.resolve(
            at: CGPoint(x: 495, y: 255),
            dragging: dragging(b1, tileSize: CGSize(width: 200, height: 160)),
            in: scene
        )?.drop
        guard case let .desktopTile(relative) = drop else { return XCTFail("expected a desktop tile drop") }
        XCTAssertEqual(relative.maxX, 1, accuracy: 0.0001)
        XCTAssertEqual(relative.maxY, 1, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 200.0 / 300, accuracy: 0.0001)
    }

    func testAFloatingWindowLeavesTheTileByTheSameRules() {
        XCTAssertEqual(resolve(CGPoint(x: 424, y: 450), dragging: f1), .beside(target: b1.token, position: .after))
        XCTAssertEqual(resolve(CGPoint(x: 336, y: 400), dragging: f1), .newColumn(before: b1.token))
        XCTAssertEqual(resolve(CGPoint(x: 540, y: 150), dragging: f1), .newColumn(before: c1.token))
        guard case .desktopTile = resolve(CGPoint(x: 450, y: 200), dragging: f1) else {
            return XCTFail("moving inside the tile places it again")
        }
    }

    func testBackWhereItCameFromChangesNothing() {
        // B is alone in its column: its own card, its sides and the gaps either side of it are where it is.
        XCTAssertNil(resolve(CGPoint(x: 424, y: 400), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 330, y: 400), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 510, y: 400), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 312, y: 400), dragging: b1))
        XCTAssertNil(resolve(CGPoint(x: 536, y: 400), dragging: b1))
        // C is the last column: the end of its line and below the strip are where it is.
        XCTAssertNil(resolve(CGPoint(x: 900, y: 150), dragging: c1))
        XCTAssertNil(resolve(CGPoint(x: 500, y: 20), dragging: c1))
        // Its own row of a shared column changes nothing; its column's side does.
        XCTAssertNil(resolve(CGPoint(x: 200, y: 480), dragging: a1))
        XCTAssertEqual(resolve(CGPoint(x: 130, y: 400), dragging: a1), .newColumn(before: a1.token))
    }

    func testOutsideTheScreenIsNoDrop() {
        XCTAssertNil(resolve(CGPoint(x: -5, y: 300), dragging: a1))
        XCTAssertNil(resolve(CGPoint(x: 500, y: 650), dragging: a1))
    }

    /// The target holds until the pointer is a few points inside the next zone, so it never flickers on a boundary.
    func testTheTargetOnlyMovesOnOnceThePointerIsClearlyInTheNextZone() {
        let side = OverviewDropZone.columnSide(column: 0, after: false)
        let row = OverviewDropZone.row(column: 0, window: a1, above: false)
        let boundary: CGFloat = 160
        XCTAssertEqual(zone(CGPoint(x: boundary + 3, y: 420)), row)
        XCTAssertEqual(zone(CGPoint(x: boundary + 3, y: 420), previous: side), side)
        XCTAssertEqual(zone(CGPoint(x: boundary + OverviewDropResolver.hysteresis - 0.5, y: 420), previous: side), side)
        XCTAssertEqual(zone(CGPoint(x: boundary + OverviewDropResolver.hysteresis + 0.5, y: 420), previous: side), row)
        // And back: leaving the row for the side needs the same margin.
        XCTAssertEqual(zone(CGPoint(x: boundary - 3, y: 420), previous: row), row)
        XCTAssertEqual(zone(CGPoint(x: boundary - OverviewDropResolver.hysteresis - 0.5, y: 420), previous: row), side)
        // A zone the scene no longer has holds nothing.
        XCTAssertEqual(zone(CGPoint(x: 130, y: 400), previous: .tab(column: 9)), side)
    }

    /// Every point of the screen is in exactly one zone.
    func testTheZonesTileTheScreen() {
        let regions = OverviewDropResolver.regions(in: scene)
        for x in stride(from: CGFloat(0.5), to: 1_000, by: 7) {
            for y in stride(from: CGFloat(0.5), to: 600, by: 7) {
                let point = CGPoint(x: x, y: y)
                XCTAssertEqual(regions.count { $0.rect.contains(point) }, 1, "\(point)")
            }
        }
    }

    /// One line: B (b1) | an empty desktop tile | C (c1).
    private lazy var emptyTileScene = OverviewDropScene(
        bounds: CGRect(x: 0, y: 0, width: 1_000, height: 600),
        columns: [
            .init(
                frame: CGRect(x: 100, y: 200, width: 200, height: 200),
                windows: [.init(handle: b1, frame: CGRect(x: 100, y: 200, width: 200, height: 200))],
                members: [b1]
            ),
            .init(frame: CGRect(x: 324, y: 200, width: 300, height: 200), windows: [], members: [], isDesktopTile: true),
            .init(
                frame: CGRect(x: 648, y: 200, width: 200, height: 200),
                windows: [.init(handle: c1, frame: CGRect(x: 648, y: 200, width: 200, height: 200))],
                members: [c1]
            )
        ],
        lineFrames: [CGRect(x: 0, y: 200, width: 1_000, height: 200)]
    )

    func testAnEmptyDesktopTileIsADropTargetAndAPlaceInTheStrip() {
        func drop(_ point: CGPoint, _ handle: WindowHandle) -> NiriOverviewDrop? {
            OverviewDropResolver.resolve(at: point, dragging: dragging(handle), in: emptyTileScene)?.drop
        }
        guard case .desktopTile = drop(CGPoint(x: 470, y: 300), c1) else {
            return XCTFail("dropping on an empty tile floats the window there")
        }
        XCTAssertEqual(drop(CGPoint(x: 312, y: 300), c1), .newColumnBeforeDesktopTile)
        XCTAssertEqual(drop(CGPoint(x: 270, y: 300), c1), .newColumnBeforeDesktopTile)
        XCTAssertEqual(drop(CGPoint(x: 636, y: 300), b1), .newColumn(before: c1.token))
        // b1 is alone right before the tile: that gap is where it already is.
        XCTAssertNil(drop(CGPoint(x: 312, y: 300), b1))
    }

    func testTheDesktopTileItselfMovesLikeAColumn() {
        func move(_ point: CGPoint) -> NiriOverviewDrop? {
            OverviewDropResolver.resolveTileMove(at: point, in: emptyTileScene)?.drop
        }
        XCTAssertEqual(move(CGPoint(x: 120, y: 300)), .moveDesktopTile(before: b1.token))
        XCTAssertEqual(move(CGPoint(x: 50, y: 300)), .moveDesktopTile(before: b1.token))
        XCTAssertEqual(move(CGPoint(x: 830, y: 300)), .moveDesktopTile(before: nil))
        XCTAssertEqual(move(CGPoint(x: 950, y: 300)), .moveDesktopTile(before: nil))
        XCTAssertEqual(move(CGPoint(x: 500, y: 50)), .moveDesktopTile(before: nil))
        // Over itself, or either side of where it is, it stays.
        XCTAssertNil(move(CGPoint(x: 470, y: 300)))
        XCTAssertNil(move(CGPoint(x: 270, y: 300)))
        XCTAssertNil(move(CGPoint(x: 660, y: 300)))
        // The middle of another column goes to its nearer side.
        XCTAssertEqual(move(CGPoint(x: 190, y: 300)), .moveDesktopTile(before: b1.token))
        XCTAssertEqual(move(CGPoint(x: 760, y: 300)), .moveDesktopTile(before: nil))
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
