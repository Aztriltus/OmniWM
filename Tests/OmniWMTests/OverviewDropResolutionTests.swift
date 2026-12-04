// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Drop zones in the arrangement drawn now, without the dragged window, in layout coordinates (y up), inside a
/// 1000 x 600 screen:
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
    /// Dragged from somewhere else; not in the scene.
    private lazy var d1 = handle(8)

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

    private func placement(_ point: CGPoint, tile: Bool = false) -> OverviewDropPlacement? {
        OverviewDropResolver.placement(at: point, in: scene, draggingTile: tile)
    }

    private func drop(
        _ placement: OverviewDropPlacement,
        at point: CGPoint = .zero,
        origin: OverviewDropPlacement? = nil
    ) -> NiriOverviewDrop? {
        OverviewDropResolver.drop(for: placement, at: point, dragging: dragging(d1), in: scene, origin: origin)
    }

    // MARK: Zones

    func testTheLeftAndRightHalvesOfAColumnMakeANewColumnOnThatSide() {
        // Outside the stacking bands, the halves decide.
        XCTAssertEqual(placement(CGPoint(x: 190, y: 450)), .column(0))
        XCTAssertEqual(placement(CGPoint(x: 210, y: 450)), .column(1))
        XCTAssertEqual(placement(CGPoint(x: 420, y: 400)), .column(1))
        XCTAssertEqual(placement(CGPoint(x: 430, y: 400)), .column(2))
        // The halves reach up and down the whole line, not only the card.
        XCTAssertEqual(placement(CGPoint(x: 130, y: 590)), .column(0))
        XCTAssertEqual(placement(CGPoint(x: 600, y: 290)), .column(2))
    }

    /// "After A", the gap between A and B, and "before B" are one place with one name, so the target cannot blink
    /// between two descriptions of it.
    func testEveryNameForOnePlaceIsTheSameTarget() {
        let afterA = placement(CGPoint(x: 280, y: 450))
        XCTAssertEqual(afterA, .column(1))
        XCTAssertEqual(placement(CGPoint(x: 312, y: 450)), afterA)
        XCTAssertEqual(placement(CGPoint(x: 340, y: 400)), afterA)
        // Below a1 and above a2 are one row.
        XCTAssertEqual(placement(CGPoint(x: 200, y: 410)), .row(column: 0, row: 1))
        XCTAssertEqual(placement(CGPoint(x: 200, y: 390)), .row(column: 0, row: 1))
        XCTAssertEqual(drop(.row(column: 0, row: 1)), .beside(target: a2.token, position: .after))
    }

    func testStackingNeedsTheTopOrBottomBandOfACard() {
        XCTAssertEqual(placement(CGPoint(x: 200, y: 495)), .row(column: 0, row: 0))
        XCTAssertEqual(placement(CGPoint(x: 200, y: 305)), .row(column: 0, row: 2))
        // B's card is 200 high: its bands are 44 points (22%).
        XCTAssertEqual(placement(CGPoint(x: 420, y: 500 - 43)), .row(column: 1, row: 0))
        XCTAssertEqual(placement(CGPoint(x: 420, y: 500 - 45)), .column(1))
        XCTAssertEqual(placement(CGPoint(x: 420, y: 300 + 43)), .row(column: 1, row: 1))
        XCTAssertEqual(placement(CGPoint(x: 420, y: 300 + 45)), .column(1))
    }

    /// Only the middle 60% of a card's width stacks; its outer fifths are its halves.
    func testStackingNeedsTheMiddleOfTheCardsWidth() {
        XCTAssertEqual(placement(CGPoint(x: 324 + 200 * 0.19, y: 490)), .column(1))
        XCTAssertEqual(placement(CGPoint(x: 324 + 200 * 0.21, y: 490)), .row(column: 1, row: 0))
        XCTAssertEqual(placement(CGPoint(x: 324 + 200 * 0.79, y: 490)), .row(column: 1, row: 0))
        XCTAssertEqual(placement(CGPoint(x: 324 + 200 * 0.81, y: 490)), .column(2))
    }

    func testTheTopBandOfATabbedColumnTakesTheWindowAsATab() {
        XCTAssertEqual(placement(CGPoint(x: 648, y: 490)), .tab(column: 2))
        XCTAssertEqual(drop(.tab(column: 2)), .beside(target: t1.token, position: .after))
        // Its bottom band does not stack: tabs are not rows.
        XCTAssertEqual(placement(CGPoint(x: 640, y: 310)), .column(2))
    }

    func testGapsLineStartsAndLineEndsMakeANewColumnThere() {
        XCTAssertEqual(placement(CGPoint(x: 50, y: 400)), .column(0))
        // The empty end of the first line and the start of the second are the same place in the strip.
        XCTAssertEqual(placement(CGPoint(x: 900, y: 400)), .column(3))
        XCTAssertEqual(placement(CGPoint(x: 100, y: 150)), .column(3))
        XCTAssertEqual(placement(CGPoint(x: 900, y: 150)), .column(5))
        // Between the lines, each line owns half the space.
        XCTAssertEqual(placement(CGPoint(x: 900, y: 285)), .column(3))
        XCTAssertEqual(placement(CGPoint(x: 900, y: 275)), .column(5))
    }

    func testBelowTheLastLineIsTheEndOfTheStrip() {
        XCTAssertEqual(placement(CGPoint(x: 500, y: 20)), .column(5))
        XCTAssertEqual(drop(.column(5)), .newColumn(before: nil))
    }

    func testOutsideTheScreenIsNoTarget() {
        XCTAssertNil(placement(CGPoint(x: -5, y: 300)))
        XCTAssertNil(placement(CGPoint(x: 500, y: 650)))
    }

    func testTheDesktopTileFloatsTheWindowWhereItIsHeld() throws {
        XCTAssertEqual(placement(CGPoint(x: 350, y: 160)), .desktopTile)
        guard case let .desktopTile(relative) = drop(.desktopTile, at: CGPoint(x: 350, y: 160)) else {
            return XCTFail("expected a desktop tile drop")
        }
        XCTAssertEqual(relative.minX, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.minY, 50.0 / 200, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 100.0 / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.height, 0.5, accuracy: 0.0001)
    }

    func testTheDesktopTileKeepsTheWindowInsideIt() {
        let drop = OverviewDropResolver.drop(
            for: .desktopTile,
            at: CGPoint(x: 495, y: 255),
            dragging: dragging(d1, tileSize: CGSize(width: 200, height: 160)),
            in: scene,
            origin: nil
        )
        guard case let .desktopTile(relative) = drop else { return XCTFail("expected a desktop tile drop") }
        // Inside the tile's frame: one border's width short of the tile's edge (the tile here is 300 by 200).
        XCTAssertEqual(relative.maxX, 1 - DesktopTileFrameGeometry.borderWidth / 300, accuracy: 0.0001)
        XCTAssertEqual(relative.maxY, 1 - DesktopTileFrameGeometry.borderWidth / 200, accuracy: 0.0001)
        XCTAssertEqual(relative.width, 200.0 / 300, accuracy: 0.0001)
    }

    /// The desktop tile itself reads every column by halves: it cannot stack.
    func testTheDraggedDesktopTileReadsColumnsByHalves() {
        XCTAssertEqual(placement(CGPoint(x: 190, y: 495), tile: true), .column(0))
        XCTAssertEqual(placement(CGPoint(x: 648, y: 490), tile: true), .column(3))
    }

    // MARK: Drops

    func testANewColumnIsNamedByTheColumnItGoesBefore() {
        XCTAssertEqual(drop(.column(0)), .newColumn(before: a1.token))
        XCTAssertEqual(drop(.column(1)), .newColumn(before: b1.token))
        XCTAssertEqual(drop(.column(3)), .newColumn(before: f1.token))
        XCTAssertEqual(drop(.column(4)), .newColumn(before: c1.token))
    }

    func testRowsStackAboveTheWindowBelowThemOrUnderTheLast() {
        // Niri order runs bottom to top in this strip: `.after` is above the target on screen.
        XCTAssertEqual(drop(.row(column: 0, row: 0)), .beside(target: a1.token, position: .after))
        XCTAssertEqual(drop(.row(column: 0, row: 2)), .beside(target: a2.token, position: .before))
        XCTAssertEqual(drop(.row(column: 1, row: 1)), .beside(target: b1.token, position: .before))
    }

    func testBackWhereItCameFromChangesNothingExceptInsideTheTile() {
        XCTAssertNil(drop(.column(1), origin: .column(1)))
        XCTAssertNil(drop(.row(column: 0, row: 1), origin: .row(column: 0, row: 1)))
        XCTAssertNil(drop(.tab(column: 2), origin: .tab(column: 2)))
        XCTAssertNotNil(drop(.column(2), origin: .column(1)))
        guard case .desktopTile = drop(.desktopTile, at: CGPoint(x: 350, y: 160), origin: .desktopTile) else {
            return XCTFail("moving inside the tile places it again")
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

    func testAnEmptyDesktopTileIsATargetAndAPlaceInTheStrip() {
        XCTAssertEqual(OverviewDropResolver.placement(at: CGPoint(x: 470, y: 300), in: emptyTileScene), .desktopTile)
        XCTAssertEqual(OverviewDropResolver.placement(at: CGPoint(x: 312, y: 300), in: emptyTileScene), .column(1))
        XCTAssertEqual(
            OverviewDropResolver.drop(for: .column(1), at: .zero, dragging: dragging(d1), in: emptyTileScene, origin: nil),
            .newColumnBeforeDesktopTile
        )
        // The tile's only member, dragged out to just before it, names the tile by itself.
        var holding = emptyTileScene
        holding = OverviewDropScene(
            bounds: holding.bounds,
            columns: holding.columns.enumerated().map { index, column in
                var column = column
                if index == 1 { column.holdsDragged = true }
                return column
            },
            lineFrames: holding.lineFrames
        )
        XCTAssertEqual(
            OverviewDropResolver.drop(for: .column(1), at: .zero, dragging: dragging(d1), in: holding, origin: nil),
            .newColumn(before: d1.token)
        )
    }

    func testTheDesktopTileItselfMovesLikeAColumn() {
        // The tile is dragged: the scene without it is B | C, and it was between them (`.column(1)`).
        let scene = OverviewDropScene(
            bounds: emptyTileScene.bounds,
            columns: [emptyTileScene.columns[0], emptyTileScene.columns[2]],
            lineFrames: emptyTileScene.lineFrames
        )
        func move(_ placement: OverviewDropPlacement) -> NiriOverviewDrop? {
            OverviewDropResolver.tileMove(for: placement, in: scene, origin: .column(1))
        }
        XCTAssertEqual(move(.column(0)), .moveDesktopTile(before: b1.token))
        XCTAssertEqual(move(.column(2)), .moveDesktopTile(before: nil))
        XCTAssertNil(move(.column(1)))
        XCTAssertNil(move(.desktopTile))
    }

    // MARK: The scene drawn now

    /// A strip laid out as `scene` describes it, with every window, to read scenes back from.
    private func layout(draggedTabShown: Bool = true) -> OverviewLayout {
        let workspaceId = WorkspaceDescriptor.ID()
        var frames: [(WindowHandle, CGRect, Bool)] = []
        for column in scene.columns {
            for window in column.windows { frames.append((window.handle, window.frame, true)) }
        }
        frames.append((t2, scene.columns[2].frame, false))
        let items = frames.map { handle, frame, displayed in
            var item = OverviewWindowItem(
                handle: handle, windowId: handle.id.windowId, workspaceId: workspaceId, title: "W", appName: "A",
                appIcon: nil, originalFrame: frame, overviewFrame: frame, matchesSearch: true
            )
            item.isDisplayed = displayed
            return item
        }
        var section = OverviewWorkspaceSection(
            workspaceId: workspaceId, name: "Strip", windows: items, sectionFrame: scene.bounds, labelFrame: .zero,
            gridFrame: scene.bounds, isActive: true, visibleFrame: scene.bounds, ribbonFrame: scene.bounds,
            orientation: .horizontal
        )
        section.lineFrames = scene.lineFrames
        var layout = OverviewLayout()
        layout.replaceWorkspaceSections([section])
        layout.niriColumnsByWorkspace[workspaceId] = scene.columns.enumerated().map { index, column in
            OverviewNiriColumn(
                workspaceId: workspaceId, columnIndex: index, frame: column.frame, windowHandles: column.members,
                isTabbed: column.isTabbed, isDesktopTile: column.isDesktopTile, line: column.line
            )
        }
        return layout
    }

    private func readScene(dragging item: OverviewDragItem) throws -> OverviewDropScene {
        let layout = layout()
        let workspaceId = try XCTUnwrap(layout.workspaceSections.first?.workspaceId)
        return try XCTUnwrap(layout.dropScene(for: workspaceId, dragging: item))
    }

    func testTheSceneLeavesTheDraggedWindowOutAndNamesWhereItIsDrawn() throws {
        // Alone in its column: the column goes, and the slot is its card.
        let lone = try readScene(dragging: .window(b1))
        XCTAssertEqual(lone.columns.map(\.members), [[a1, a2], [t1, t2], [f1], [c1]])
        XCTAssertEqual(lone.shown, .column(1))
        XCTAssertEqual(lone.slot, scene.columns[1].frame)
        // A row of a shared column: the column stays with the other row.
        let row = try readScene(dragging: .window(a2))
        XCTAssertEqual(row.columns[0].members, [a1])
        XCTAssertTrue(row.columns[0].holdsDragged)
        XCTAssertEqual(row.shown, .row(column: 0, row: 1))
        XCTAssertEqual(row.slot, CGRect(x: 100, y: 300, width: 200, height: 95))
        // A hidden tab: the tabbed column stays.
        let tab = try readScene(dragging: .window(t2))
        XCTAssertEqual(tab.columns[2].members, [t1])
        XCTAssertEqual(tab.shown, .tab(column: 2))
        // A window in the desktop tile: no slot, the dragged card shows where it lands.
        let floating = try readScene(dragging: .window(f1))
        XCTAssertEqual(floating.shown, .desktopTile)
        XCTAssertNil(floating.slot)
        XCTAssertEqual(floating.columns[3].members, [])
        XCTAssertTrue(floating.columns[3].holdsDragged)
        // The desktop tile itself.
        let tile = try readScene(dragging: .desktopTile)
        XCTAssertEqual(tile.columns.count, 4)
        XCTAssertEqual(tile.shown, .column(3))
        XCTAssertEqual(tile.slot, scene.columns[3].frame)
    }
}
