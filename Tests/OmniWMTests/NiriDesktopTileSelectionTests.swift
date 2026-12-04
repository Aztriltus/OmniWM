// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Selecting the desktop tile on the strip and the shortcuts that act on it, empty and holding a window.
@MainActor
final class NiriDesktopTileSelectionTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 3_000, height: 1_000)
    private let gap: CGFloat = 12
    /// These tests step the tile up from the screen's narrowest width, so the engine starts it there, as a tile the
    /// user left at 1/3 would be.
    private lazy var engine: NiriLayoutEngine = {
        let engine = NiriLayoutEngine()
        engine.desktopTileMemory[.external] = DesktopTileMemory.Entry(width: ScreenFraction(1, 3))
        return engine
    }()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 7, windowId: id)
    }

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private var tile: NiriContainer {
        engine.desktopTile(in: workspaceId)!
    }

    /// Column contents left to right; the desktop tile is written as a negative first id.
    private func order() -> [[Int]] {
        engine.columns(in: workspaceId).map { column in
            let ids = column.windowNodes.map(\.token.windowId)
            return column.isDesktopTile ? [-1] + ids : ids
        }
    }

    /// Tiled windows `ids`, plus floating windows `floating` in the tile when given.
    private func strip(_ ids: [Int], floating: [Int] = []) {
        engine.syncWindows(
            (ids + floating).map(token),
            in: workspaceId,
            selectedNodeId: nil,
            focusedToken: nil,
            desktopTileMembers: Dictionary(uniqueKeysWithValues: floating.map {
                (token($0), CGRect(x: -50_000, y: -50_000, width: 300, height: 200))
            })
        )
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    private var widths: [CGFloat] {
        engine.screenProfile(in: workspaceId).widths.map { CGFloat($0.value) }
    }

    private func layout(_ state: ViewportState) {
        _ = engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 1,
            orientation: .horizontal
        )
    }

    /// A strip scrolled to its last column, with that column's window selected; the tile is far off to the left.
    private func scrolledAway(tiled: [Int], floating: [Int] = []) -> ViewportState {
        strip(tiled, floating: floating)
        for column in engine.columns(in: workspaceId) where !column.isDesktopTile {
            column.width = .proportion(1)
        }
        var state = ViewportState()
        let last = window(tiled.last!)
        state.selectedNodeId = last.id
        engine.ensureSelectionVisible(node: last, context: context, state: &state)
        layout(state)
        return state
    }

    private func assertTileInView(_ state: ViewportState, file: StaticString = #filePath, line: UInt = #line) {
        layout(state)
        guard let rect = tile.renderedFrame else { return XCTFail("tile not laid out", file: file, line: line) }
        XCTAssertGreaterThanOrEqual(rect.minX, workingFrame.minX - 0.5, file: file, line: line)
        XCTAssertLessThanOrEqual(rect.maxX, workingFrame.maxX + 0.5, file: file, line: line)
    }

    // MARK: Selecting

    func testSelectingTheEmptyTileScrollsItIntoViewAndLeavesNoWindowSelected() {
        var state = scrolledAway(tiled: [1, 2, 3])
        XCTAssertFalse(engine.isDesktopTileActive(state: state, in: workspaceId))

        XCTAssertTrue(engine.selectDesktopTile(context: context, state: &state))

        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId))
        XCTAssertNil(state.selectedNodeId)
        assertTileInView(state)
    }

    func testSelectingATileWithAWindowMakesThatWindowTheStripsOwnWithoutLeavingTheTile() {
        var state = scrolledAway(tiled: [1, 2, 3], floating: [10])

        XCTAssertTrue(engine.selectDesktopTile(context: context, state: &state))

        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId))
        XCTAssertEqual(state.selectedNodeId, window(10).id)
        assertTileInView(state)
    }

    func testTheStripsSelectionCheckKeepsTheSelectedEmptyTileActive() {
        strip([1, 2])
        var state = ViewportState()
        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        XCTAssertEqual(order(), [[1], [-1], [2]])
        XCTAssertTrue(engine.selectDesktopTile(context: context, state: &state))
        XCTAssertEqual(state.activeColumnIndex, 1)

        XCTAssertNil(engine.reconcileProjectedSelection(state: &state, in: workspaceId))

        XCTAssertEqual(state.activeColumnIndex, 1, "the strip stays on the tile rather than jumping to the first column")
        XCTAssertNil(state.selectedNodeId)
    }

    // MARK: Width

    func testTheWidthKeysStepTheEmptyTileThroughTheScreensWidthsAndStopAtTheEnds() {
        strip([1, 2])
        var state = ViewportState()
        XCTAssertEqual(tile.width, .proportion(widths.first!))

        XCTAssertFalse(engine.performDesktopTileCommand(.stepWidth(wider: false), context: context, state: &state))
        XCTAssertEqual(tile.width, .proportion(widths.first!), "narrower at the narrowest changes nothing")

        for width in widths.dropFirst() {
            XCTAssertTrue(engine.performDesktopTileCommand(.stepWidth(wider: true), context: context, state: &state))
            XCTAssertEqual(tile.width, .proportion(width))
        }
        XCTAssertFalse(engine.performDesktopTileCommand(.stepWidth(wider: true), context: context, state: &state))
        XCTAssertEqual(tile.width, .proportion(widths.last!), "wider at the widest changes nothing")
        XCTAssertEqual(order(), [[-1], [1], [2]])
    }

    func testOverviewsWidthStepIsItsOwnUndoStepSoUndoingAnEarlierStepNeverNarrowsTheTile() {
        strip([1, 2])
        var state = ViewportState()
        // An earlier step: the tile moved right.
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)
        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        XCTAssertEqual(order(), [[1], [-1], [2]])

        // Overview widens the tile.
        XCTAssertTrue(engine.stepDesktopTileWidthAsUndoStep(
            tile, wider: true, focused: nil, context: context, state: &state
        ))
        XCTAssertEqual(tile.width, .proportion(widths[1]))

        // The first undo takes back the widening only; the move stays.
        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
        XCTAssertEqual(tile.width, .proportion(widths[0]))
        XCTAssertEqual(order(), [[1], [-1], [2]])

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))
        XCTAssertEqual(tile.width, .proportion(widths[1]))
    }

    func testTheWidthKeysStepATileHoldingAWindow() {
        strip([1], floating: [10])
        var state = ViewportState()

        XCTAssertTrue(engine.performDesktopTileCommand(.stepWidth(wider: true), context: context, state: &state))

        XCTAssertEqual(tile.width, .proportion(widths[1]))
        XCTAssertEqual(order(), [[-1, 10], [1]])
    }

    func testFullWidthTogglesTheTile() {
        strip([1, 2])
        var state = ViewportState()

        XCTAssertTrue(engine.performDesktopTileCommand(.toggleFullWidth, context: context, state: &state))
        XCTAssertTrue(tile.isFullWidth)
        XCTAssertFalse(engine.performDesktopTileCommand(.stepWidth(wider: true), context: context, state: &state))

        XCTAssertTrue(engine.performDesktopTileCommand(.toggleFullWidth, context: context, state: &state))
        XCTAssertFalse(tile.isFullWidth)
        XCTAssertEqual(tile.width, .proportion(widths.first!))
    }

    // MARK: Order

    func testTheMoveKeysReorderTheEmptyTileAndStopAtTheEndsOfTheStrip() {
        strip([1, 2])
        var state = ViewportState()

        XCTAssertFalse(engine.performDesktopTileCommand(.move(.left), context: context, state: &state))
        XCTAssertEqual(order(), [[-1], [1], [2]])

        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        XCTAssertEqual(order(), [[1], [-1], [2]])
        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        XCTAssertEqual(order(), [[1], [2], [-1]])
        XCTAssertFalse(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        XCTAssertEqual(order(), [[1], [2], [-1]])

        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId), "the moved tile stays selected")
        assertTileInView(state)

        XCTAssertTrue(engine.performDesktopTileCommand(.move(.left), context: context, state: &state))
        XCTAssertEqual(order(), [[1], [-1], [2]])
    }

    func testTheMoveKeysCarryTheTilesWindowsWithIt() {
        strip([1, 2], floating: [10, 11])
        var state = ViewportState()

        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))

        XCTAssertEqual(order(), [[1], [-1, 10, 11], [2]])
    }

    // MARK: Undo

    func testUndoAndRedoCoverTheTilesWidthAndPlace() {
        strip([1, 2])
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)
        XCTAssertTrue(engine.performDesktopTileCommand(.move(.right), context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        let afterMove = engine.layoutSnapshot(in: workspaceId, focused: nil)
        XCTAssertTrue(engine.performDesktopTileCommand(.stepWidth(wider: true), context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: afterMove)
        XCTAssertEqual(order(), [[1], [-1], [2]])
        XCTAssertEqual(tile.width, .proportion(widths[1]))

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
        XCTAssertEqual(tile.width, .proportion(widths.first!))
        XCTAssertEqual(order(), [[1], [-1], [2]])

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
        XCTAssertEqual(order(), [[-1], [1], [2]])

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))
        XCTAssertEqual(order(), [[1], [-1], [2]])
    }

    func testAWidthStepPastTheEndIsNotAnUndoStep() {
        strip([1, 2])
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)

        XCTAssertFalse(engine.performDesktopTileCommand(.stepWidth(wider: false), context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)

        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
    }
}
