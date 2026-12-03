// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class NiriDesktopTileTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 3_000, height: 1_000)
    private let gap: CGFloat = 12
    private lazy var engine = NiriLayoutEngine()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 7, windowId: id)
    }

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private var tile: NiriContainer? {
        engine.desktopTile(in: workspaceId)
    }

    /// Column contents left to right; the desktop tile is written as a negative first id.
    private func order() -> [[Int]] {
        engine.columns(in: workspaceId).map { column in
            let ids = column.windowNodes.map(\.token.windowId)
            return column.isDesktopTile ? [-1] + ids : ids
        }
    }

    private func open(_ ids: ClosedRange<Int>, focused: Int? = nil) {
        for id in ids {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil, focusedToken: focused.map(token))
        }
    }

    private func float(_ id: Int, size: CGSize = CGSize(width: 400, height: 300), focused: Int? = nil) {
        engine.addDesktopTileWindow(
            token: token(id), arrivalSize: size, to: workspaceId, focusedToken: focused.map(token)
        )
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    private func layout(_ state: ViewportState = ViewportState()) -> [WindowToken: CGRect] {
        engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 1,
            orientation: .horizontal
        )
    }

    private func assertEqual(
        _ lhs: CGRect?,
        _ rhs: CGRect?,
        accuracy: CGFloat = 1,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let lhs, let rhs else {
            XCTFail("missing frame \(String(describing: lhs)) \(String(describing: rhs))", file: file, line: line)
            return
        }
        XCTAssertEqual(lhs.minX, rhs.minX, accuracy: accuracy, "minX", file: file, line: line)
        XCTAssertEqual(lhs.minY, rhs.minY, accuracy: accuracy, "minY", file: file, line: line)
        XCTAssertEqual(lhs.width, rhs.width, accuracy: accuracy, "width", file: file, line: line)
        XCTAssertEqual(lhs.height, rhs.height, accuracy: accuracy, "height", file: file, line: line)
    }

    // MARK: Lifecycle

    func testTheFirstFloatingWindowOpensTheTileRightOfTheFocusedColumnAtTheOpeningWidth() {
        open(1 ... 3)

        float(10, focused: 2)

        XCTAssertEqual(order(), [[1], [2], [-1, 10], [3]])
        let opening = CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value)
        XCTAssertEqual(tile?.width, .proportion(opening))

        float(11, focused: 1)

        XCTAssertEqual(order(), [[1], [2], [-1, 10, 11], [3]])
    }

    func testWithNothingFocusedTheTileOpensAtTheEnd() {
        open(1 ... 2)

        float(10)

        XCTAssertEqual(order(), [[1], [2], [-1, 10]])
    }

    func testTheTileClosesWithItsLastWindow() {
        open(1 ... 2)
        float(10, focused: 1)
        float(11)

        engine.removeWindow(token: token(10), in: workspaceId)
        XCTAssertEqual(order(), [[1], [-1, 11], [2]])

        engine.removeWindow(token: token(11), in: workspaceId)
        XCTAssertEqual(order(), [[1], [2]])
        XCTAssertNil(tile)
    }

    // MARK: Tiled windows stay out

    func testANewTiledWindowOpensRightOfTheTileWhenAFloatingWindowIsFocused() {
        engine.screenProfile = ScreenProfile(kind: .large)
        XCTAssertEqual(engine.screenProfile(in: workspaceId).rows, 2)
        open(1 ... 1)
        float(10, focused: 1)
        engine.noteOpeningWindow(token(2))

        open(2 ... 2, focused: 10)

        XCTAssertEqual(order(), [[1], [-1, 10], [2]])
    }

    func testAutomaticRowsNeverStackIntoTheTile() {
        engine.screenProfile = ScreenProfile(kind: .large)
        open(1 ... 1)
        float(10, focused: 1)
        engine.noteOpeningWindow(token(2))
        engine.noteOpeningWindow(token(3))

        open(2 ... 2, focused: 1)
        open(3 ... 3, focused: 1)

        // 2 goes under 1 (index 0 is the visual bottom, so it comes first); the column is then full, so 3 opens its own
        // column; the tile is left alone.
        XCTAssertEqual(order(), [[2, 1], [3], [-1, 10]])
    }

    func testATileAloneIsNotLaidOutAsASingleFullScreenWindow() {
        float(10)

        XCTAssertNil(engine.singleWindowLayoutContext(in: workspaceId))
    }

    func testMovesNeverCarryAWindowIntoOrOutOfTheTile() {
        open(1 ... 2)
        float(10, focused: 1)
        float(11)
        var state = ViewportState()

        // Shift+Up on a floating window does nothing; Shift+Left moves the whole tile.
        XCTAssertNil(engine.shortcutMoveVertically(window(10), direction: .up, context: context, state: &state))
        XCTAssertEqual(
            engine.shortcutMoveSideways(window(10), direction: .left, context: context, state: &state),
            .columnMoved
        )
        XCTAssertEqual(order(), [[-1, 10, 11], [1], [2]])
        // Shift+Up on the tiled window right of the tile joins the column on its other side.
        XCTAssertEqual(
            engine.shortcutMoveVertically(window(1), direction: .up, context: context, state: &state),
            .windowJoinedColumn
        )
        XCTAssertEqual(order(), [[-1, 10, 11], [2, 1]])
        XCTAssertFalse(engine.consumeWindow(
            window(2), into: tile!, enteringFrom: .right, context: context, state: &state
        ))
        XCTAssertFalse(engine.toggleColumnTabbed(tile!, in: workspaceId, motion: .disabled, orientation: .horizontal))
        XCTAssertEqual(order(), [[-1, 10, 11], [2, 1]])
    }

    // MARK: Width and order

    func testTheTileStepsThroughTheScreensWidthsAndReorders() {
        open(1 ... 2)
        float(10, focused: 1)
        var state = ViewportState()
        let column = tile!

        XCTAssertTrue(engine.stepContainerPrimarySpan(column, wider: true, context: context, state: &state))
        XCTAssertEqual(column.width, .proportion(2.0 / 3.0))
        engine.toggleContainerFullPrimarySpan(column, context: context, state: &state)
        XCTAssertTrue(column.isFullWidth)
        XCTAssertTrue(engine.moveColumn(column, direction: .right, context: context, state: &state))

        XCTAssertEqual(order(), [[1], [2], [-1, 10]])
    }

    func testAMinimumWiderThanTheTileWidensItToTheNextScreenWidthThatFits() {
        open(1 ... 1)
        float(10, focused: 1)
        engine.updateWindowConstraints(
            for: token(10),
            constraints: WindowSizeConstraints(
                minSize: CGSize(width: 1_600, height: 1), maxSize: .zero, isFixed: false
            ),
            in: workspaceId,
            motion: .disabled
        )

        XCTAssertTrue(engine.fitDesktopTileWidth(in: workspaceId, workingSpan: workingFrame.width, gap: gap))

        // 1/2 of 3,000 is 1,482 wide; 2/3 is the narrowest width that fits 1,600.
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
        XCTAssertFalse(engine.fitDesktopTileWidth(in: workspaceId, workingSpan: workingFrame.width, gap: gap))
    }

    // MARK: Frames

    func testFloatingWindowsFollowTheTileAcrossAScrollAndAResize() throws {
        open(1 ... 1)
        float(10, size: CGSize(width: 400, height: 300), focused: 1)
        float(11, size: CGSize(width: 400, height: 300))

        let first = layout()
        let column = try XCTUnwrap(tile)
        let rect = try XCTUnwrap(column.renderedFrame)
        // Centred at their own size, the second stepped past the first.
        assertEqual(first[token(10)], CGRect(x: rect.midX - 200, y: rect.midY - 150, width: 400, height: 300))
        let step = DesktopTileGeometry.cascadeStep
        assertEqual(first[token(11)], first[token(10)]?.offsetBy(dx: step, dy: -step))
        let relative = try XCTUnwrap(window(10).tileFrame)

        var scrolled = ViewportState()
        scrolled.viewOffset = 300
        let second = layout(scrolled)
        let scrolledRect = try XCTUnwrap(column.renderedFrame)
        XCTAssertEqual(scrolledRect.minX, rect.minX - 300, accuracy: 1)
        assertEqual(second[token(10)], first[token(10)]?.offsetBy(dx: -300, dy: 0))

        column.width = .proportion(1)
        column.invalidateCachedPrimarySpan(orientation: .horizontal)
        var onTile = ViewportState()
        onTile.activeColumnIndex = 1
        let third = layout(onTile)
        let widenedRect = try XCTUnwrap(column.renderedFrame)
        XCTAssertGreaterThan(widenedRect.width, rect.width + 100)
        assertEqual(third[token(10)], DesktopTileGeometry.denormalized(relative, in: widenedRect))
        XCTAssertEqual(window(10).tileFrame, relative)
    }

    func testAMovedWindowIsKeptWherePutAndPulledBackInsideTheTile() throws {
        open(1 ... 1)
        float(10, focused: 1)
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)

        let inside = CGRect(x: rect.minX + 20, y: rect.minY + 30, width: 300, height: 200)
        assertEqual(engine.adoptDesktopTileFrame(inside, for: token(10), in: workspaceId), inside)
        assertEqual(layout()[token(10)], inside)

        let hangingOut = CGRect(x: rect.maxX - 100, y: rect.minY + 30, width: 300, height: 2 * rect.height)
        let adopted = engine.adoptDesktopTileFrame(hangingOut, for: token(10), in: workspaceId)
        assertEqual(adopted, CGRect(x: rect.maxX - 300, y: rect.minY, width: 300, height: rect.height))
        assertEqual(layout()[token(10)], adopted)
    }

    func testAParkedTileParksItsWindows() throws {
        open(1 ... 3)
        float(10, focused: 3)
        var state = ViewportState()
        state.activeColumnIndex = 0

        let result = engine.calculateLayoutWithVisibility(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 1,
            orientation: .horizontal
        )

        XCTAssertNotNil(result.frames[token(10)])
        XCTAssertNotNil(result.hiddenHandles[token(10)])
    }

    // MARK: Mod+G

    func testFloatingAWindowMovesItIntoTheTileAndTilingItTakesItOutRightOfTheTile() {
        open(1 ... 3)
        let tokens = [1, 2, 3, 4].map(token)
        engine.syncWindows(tokens, in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])
        XCTAssertEqual(order(), [[1], [2], [3], [4]])
        let size = CGSize(width: 500, height: 400)

        engine.syncWindows(
            tokens, in: workspaceId, selectedNodeId: nil, desktopTileMembers: [token(2): size, token(4): size]
        )

        XCTAssertEqual(order(), [[1], [-1, 2, 4], [3]])
        XCTAssertEqual(window(2).tileArrivalSize, size)

        engine.syncWindows(tokens, in: workspaceId, selectedNodeId: nil, desktopTileMembers: [token(4): size])

        XCTAssertEqual(order(), [[1], [-1, 4], [2], [3]])
        let opening = CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value)
        XCTAssertEqual(engine.findColumn(containing: window(2), in: workspaceId)?.width, .proportion(opening))
        XCTAssertNil(window(2).tileFrame)

        engine.syncWindows(tokens, in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])

        XCTAssertEqual(order(), [[1], [4], [2], [3]])
        XCTAssertNil(tile)
    }

    func testANewFloatingWindowJoinsTheTileOnSync() {
        open(1 ... 2)
        let size = CGSize(width: 300, height: 200)

        engine.syncWindows(
            [1, 2, 9].map(token), in: workspaceId, selectedNodeId: nil, focusedToken: token(1),
            desktopTileMembers: [token(9): size]
        )

        XCTAssertEqual(order(), [[1], [-1, 9], [2]])
    }

    // MARK: Undo

    func testUndoBringsBackTheTilesPlaceAndWidthButNotWhereItsWindowsWereMoved() {
        open(1 ... 2)
        float(10, focused: 1)
        window(10).tileFrame = CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3)
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)

        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        let moved = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        window(10).tileFrame = moved
        XCTAssertEqual(order(), [[1], [2], [-1, 10]])

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[1], [-1, 10], [2]])
        XCTAssertEqual(tile?.width, .proportion(0.5))
        XCTAssertEqual(window(10).tileFrame, moved)

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[1], [2], [-1, 10]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
    }

    func testMovingAFloatingWindowInsideTheTileIsNotAnUndoStep() throws {
        open(1 ... 1)
        float(10, focused: 1)
        window(10).tileFrame = CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3)
        let before = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId, focused: nil))

        window(10).tileFrame = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)

        let after = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId, focused: nil))
        XCTAssertTrue(after.hasSameLayout(as: before))
    }
}
