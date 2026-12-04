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

    private func float(_ id: Int, size: CGSize = CGSize(width: 400, height: 300), at origin: CGPoint? = nil) {
        engine.addDesktopTileWindow(token: token(id), arrivalSize: size, arrivalOrigin: origin, to: workspaceId)
    }

    /// A sync as the app runs it: every window, with the floating ones given as tile members.
    private func sync(_ ids: [Int], members: [Int: CGRect] = [:], focused: Int? = nil) {
        engine.syncWindows(
            ids.map(token),
            in: workspaceId,
            selectedNodeId: nil,
            focusedToken: focused.map(token),
            desktopTileMembers: Dictionary(uniqueKeysWithValues: members.map { (token($0.key), $0.value) })
        )
    }

    /// The width a tile starts at when nothing is remembered: the screen's opening width, not its narrowest.
    private var opening: CGFloat {
        CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value)
    }

    /// A frame somewhere off the strip, for a window whose only arrival fact that matters is its size.
    private func offStrip(_ size: CGSize = CGSize(width: 500, height: 400)) -> CGRect {
        CGRect(origin: CGPoint(x: -50_000, y: -50_000), size: size)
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

    func testAFreshStripHasTheTileFirstAtTheOpeningWidth() {
        sync([])

        XCTAssertEqual(order(), [[-1]])
        XCTAssertEqual(tile?.width, .proportion(opening))
        XCTAssertEqual(tile?.presetWidthIdx, engine.screenProfile(in: workspaceId).widths.firstIndex(of: engine.screenProfile(in: workspaceId).openingWidth))

        sync([1, 2])

        XCTAssertEqual(order(), [[-1], [1], [2]])
    }

    func testATileMadeForAStripThatHasColumnsStartsItAtTheOpeningWidth() {
        open(1 ... 3)

        float(10)

        XCTAssertEqual(order(), [[-1, 10], [1], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(opening))
        float(11)
        XCTAssertEqual(order(), [[-1, 10, 11], [1], [2], [3]])
    }

    func testTheTileStaysWhenItsLastWindowCloses() {
        open(1 ... 2)
        float(10)
        float(11)

        engine.removeWindow(token: token(10), in: workspaceId)
        XCTAssertEqual(order(), [[-1, 11], [1], [2]])

        engine.removeWindow(token: token(11), in: workspaceId)
        XCTAssertEqual(order(), [[-1], [1], [2]])
        XCTAssertNotNil(tile)
    }

    func testTheTileStaysWhenItsLastWindowIsRemovedWithTheStripsRemovalPass() {
        open(1 ... 2)
        float(10)
        var state = ViewportState()
        state.selectedNodeId = window(10).id

        let result = engine.removeWindows(
            [token(10)], context: context, state: &state, selectedNodeId: window(10).id, removedNodeIds: []
        )

        XCTAssertEqual(order(), [[-1], [1], [2]])
        XCTAssertTrue(result.removedColumnIndicesBefore.isEmpty)
        // Selection falls to a window, never to the empty tile.
        XCTAssertEqual(state.selectedNodeId, window(1).id)
    }

    func testClosingTheTilesLastWindowSelectsTheRightNeighbourThenTheLeft() {
        open(1 ... 3)
        float(10)
        var state = ViewportState()
        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertEqual(order(), [[1], [-1, 10], [2], [3]])
        state.activeColumnIndex = 1
        state.selectedNodeId = window(10).id

        _ = engine.removeWindows(
            [token(10)], context: context, state: &state, selectedNodeId: window(10).id, removedNodeIds: []
        )
        XCTAssertEqual(state.selectedNodeId, window(2).id, "the right neighbour, not the far-left window")

        // Last on the strip: only a left neighbour remains.
        float(11)
        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertEqual(order(), [[1], [2], [3], [-1, 11]])
        state.activeColumnIndex = 3
        state.selectedNodeId = window(11).id

        _ = engine.removeWindows(
            [token(11)], context: context, state: &state, selectedNodeId: window(11).id, removedNodeIds: []
        )
        XCTAssertEqual(state.selectedNodeId, window(3).id)
    }

    func testAFloatingWindowThatLeftTheStripComesBackToItsPlaceAndSize() throws {
        open(1 ... 2)
        float(10)
        _ = layout()
        let placed = try XCTUnwrap(window(10).tileFrame)

        // Native fullscreen takes the window off the strip; leaving it brings it back, with only its on-screen frame
        // to go by.
        engine.removeWindow(token: token(10), in: workspaceId)
        engine.addDesktopTileWindow(
            token: token(10), arrivalSize: CGSize(width: 2_900, height: 1_000), arrivalOrigin: .zero, to: workspaceId
        )

        XCTAssertEqual(window(10).tileFrame, placed)
        XCTAssertNil(window(10).tileArrivalSize)
    }

    func testTheTileKeepsItsPlaceAndWidthWhileEmpty() {
        sync([1, 2])
        var state = ViewportState()
        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        let width = tile?.width

        sync([1, 2, 3], members: [3: offStrip()])
        sync([1, 2])
        sync([1, 2, 4], focused: 2)

        XCTAssertEqual(order(), [[1], [-1], [2], [4]])
        XCTAssertEqual(tile?.width, width)
    }

    func testAStripWithOnlyTheEmptyTileIsValidAndANewWindowNeverOpensInIt() {
        sync([])
        XCTAssertNil(engine.validateSelection(nil, in: workspaceId))
        XCTAssertTrue(layout().isEmpty)

        _ = engine.addWindow(token: token(1), to: workspaceId, afterSelection: nil)

        XCTAssertEqual(order(), [[-1], [1]])
        XCTAssertEqual(engine.validateSelection(nil, in: workspaceId), window(1).id)
    }

    // MARK: Tiled windows stay out

    func testANewTiledWindowOpensRightOfTheTileWhenAFloatingWindowIsFocused() {
        engine.screenProfile = ScreenProfile(kind: .large)
        XCTAssertEqual(engine.screenProfile(in: workspaceId).rows, 2)
        open(1 ... 1)
        float(10)
        engine.noteOpeningWindow(token(2))

        open(2 ... 2, focused: 10)

        XCTAssertEqual(order(), [[-1, 10], [2], [1]])
    }

    func testAutomaticRowsNeverStackIntoTheTile() {
        engine.screenProfile = ScreenProfile(kind: .large)
        sync([])
        engine.noteOpeningWindow(token(1))
        open(1 ... 1)
        engine.noteOpeningWindow(token(2))
        engine.noteOpeningWindow(token(3))

        open(2 ... 2, focused: 1)
        open(3 ... 3, focused: 1)

        // 2 goes under 1 (index 0 is the visual bottom, so it comes first); the column is then full, so 3 opens its own
        // column; the empty tile is left alone.
        XCTAssertEqual(order(), [[-1], [2, 1], [3]])
    }

    func testATileAloneIsNotLaidOutAsASingleFullScreenWindow() {
        float(10)

        XCTAssertNil(engine.singleWindowLayoutContext(in: workspaceId))
    }

    func testALoneTiledWindowBesideTheEmptyTileKeepsItsWidthAndLeavesTheTileUncovered() throws {
        sync([1])
        XCTAssertNil(engine.singleWindowLayoutContext(in: workspaceId))
        var state = ViewportState()
        state.activeColumnIndex = 1

        let frame = try XCTUnwrap(layout(state)[token(1)])

        let opening = CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value)
        XCTAssertEqual(frame.width, DesktopTileGeometry.columnSpan(share: opening, workingSpan: 3_000, gap: gap), accuracy: 2)
        let rect = try XCTUnwrap(tile?.renderedFrame)
        XCTAssertFalse(rect.intersects(frame))
    }

    func testTheStripScrollsToTheEmptyTile() throws {
        sync([1, 2, 3, 4])
        for column in engine.columns(in: workspaceId) where !column.isDesktopTile {
            column.width = .proportion(1)
        }
        var state = ViewportState()
        state.selectedNodeId = window(4).id
        engine.ensureSelectionVisible(node: window(4), context: context, state: &state)
        _ = layout(state)
        XCTAssertFalse(workingFrame.contains(try XCTUnwrap(tile?.renderedFrame)))

        engine.ensureSelectionVisible(node: try XCTUnwrap(tile), context: context, state: &state)
        _ = layout(state)

        XCTAssertEqual(state.activeColumnIndex, 0)
        let rect = try XCTUnwrap(tile?.renderedFrame)
        XCTAssertGreaterThanOrEqual(rect.minX, workingFrame.minX - 0.5)
        XCTAssertLessThanOrEqual(rect.maxX, workingFrame.maxX + 0.5)
    }

    func testMovesNeverCarryAWindowIntoOrOutOfTheTile() {
        open(1 ... 2)
        float(10)
        float(11)
        var state = ViewportState()

        // Shift+Up on a floating window does nothing.
        XCTAssertNil(engine.shortcutMoveVertically(window(10), direction: .up, context: context, state: &state))
        // Shift+Up on the tiled window right of the tile joins the column on its other side.
        XCTAssertEqual(
            engine.shortcutMoveVertically(window(1), direction: .up, context: context, state: &state),
            .windowJoinedColumn
        )
        XCTAssertEqual(order(), [[-1, 10, 11], [2, 1]])
        // Shift+Right on a floating window moves the whole tile.
        XCTAssertEqual(
            engine.shortcutMoveSideways(window(10), direction: .right, context: context, state: &state),
            .columnMoved
        )
        XCTAssertEqual(order(), [[2, 1], [-1, 10, 11]])
        XCTAssertFalse(engine.consumeWindow(
            window(2), into: tile!, enteringFrom: .left, context: context, state: &state
        ))
        XCTAssertFalse(engine.toggleColumnTabbed(tile!, in: workspaceId, motion: .disabled, orientation: .horizontal))
        XCTAssertEqual(order(), [[2, 1], [-1, 10, 11]])
    }

    // MARK: Width and order

    func testTheTileStepsThroughTheScreensWidthsAndReorders() {
        open(1 ... 2)
        float(10)
        var state = ViewportState()
        let column = tile!

        XCTAssertTrue(engine.stepContainerPrimarySpan(column, wider: true, context: context, state: &state))
        XCTAssertEqual(column.width, .proportion(2.0 / 3.0))
        engine.toggleContainerFullPrimarySpan(column, context: context, state: &state)
        XCTAssertTrue(column.isFullWidth)
        XCTAssertTrue(engine.moveColumn(column, direction: .right, context: context, state: &state))

        XCTAssertEqual(order(), [[1], [-1, 10], [2]])
    }

    func testHidingOneFloatingWindowsAppNeverNarrowsTheTileToAnotherWindowsFixedWidth() throws {
        open(1 ... 2)
        float(10)
        float(11, size: CGSize(width: 400, height: 300))
        // A fixed-size floating panel (no resize controls): its minimum and maximum width are its own width.
        engine.updateWindowConstraints(
            for: token(11), constraints: .fixed(size: CGSize(width: 400, height: 300)), in: workspaceId,
            motion: .disabled
        )
        let state = ViewportState()
        let half = (workingFrame.width - gap) * 0.5 - gap
        _ = layout(state)
        XCTAssertEqual(try XCTUnwrap(tile?.frame?.width), half, accuracy: 0.5)

        // Window 10's app is hidden (Cmd+H): the tile is laid out from its other windows only.
        engine.setProjectionExclusions([token(10)], in: workspaceId)
        _ = layout(state)

        XCTAssertEqual(try XCTUnwrap(tile?.frame?.width), half, accuracy: 0.5, "not window 11's 400")
        XCTAssertEqual(tile?.width, .proportion(0.5))
    }

    func testAMinimumWiderThanTheTileWidensItToTheNextScreenWidthThatFits() {
        open(1 ... 1)
        float(10)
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

    func testANonResizableWindowWiderThanEveryWidthTakesTheFullScreenAtTheTilesLeftEdge() throws {
        open(1 ... 1)
        let size = CGSize(width: 3_200, height: 1_200)
        float(10, size: size)
        engine.updateWindowConstraints(
            for: token(10), constraints: .fixed(size: size), in: workspaceId, motion: .disabled
        )

        XCTAssertTrue(engine.fitDesktopTileWidth(in: workspaceId, workingSpan: workingFrame.width, gap: gap))
        XCTAssertEqual(tile?.width, .proportion(1))

        let frame = try XCTUnwrap(layout()[token(10)])
        let rect = try XCTUnwrap(tile?.renderedFrame)
        // It keeps its size: left edges meet and it overhangs the right; taller than the tile, its top meets the
        // tile's top (y is up) and it overhangs the bottom.
        XCTAssertEqual(frame.size, size)
        XCTAssertEqual(frame.minX, rect.minX, accuracy: 1)
        XCTAssertEqual(frame.maxY, rect.maxY, accuracy: 1)
    }

    // MARK: Frames

    func testFloatingWindowsFollowTheTileAcrossAScrollAndAResize() throws {
        open(1 ... 1)
        float(10, size: CGSize(width: 400, height: 300))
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
        let third = layout()
        let widenedRect = try XCTUnwrap(column.renderedFrame)
        XCTAssertGreaterThan(widenedRect.width, rect.width + 100)
        // Held at the same place from the tile's top-left corner, at the same size: a wider tile moves no window.
        assertEqual(third[token(10)], DesktopTileGeometry.absolute(relative, in: widenedRect))
        XCTAssertEqual(third[token(10)]?.size, first[token(10)]?.size)
        XCTAssertEqual(window(10).tileFrame, relative)
    }

    func testAWindowDraggedWithThePointerIsKeptWherePutAndPulledBackInsideTheTile() throws {
        open(1 ... 1)
        float(10)
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)

        let inside = CGRect(x: rect.minX + 20, y: rect.minY + 30, width: 300, height: 200)
        assertEqual(engine.settleDesktopTilePointerMove(inside, for: token(10), in: workspaceId), inside)
        assertEqual(layout()[token(10)], inside)

        let hangingOut = CGRect(x: rect.maxX - 100, y: rect.minY + 30, width: 300, height: 2 * rect.height)
        let adopted = engine.settleDesktopTilePointerMove(hangingOut, for: token(10), in: workspaceId)
        // Pulled in to the inside of the tile's frame, not to its outer edge.
        let inner = DesktopTileFrameGeometry.innerRect(tile: rect)
        assertEqual(adopted, CGRect(x: inner.maxX - 300, y: inner.minY, width: 300, height: inner.height))
        assertEqual(layout()[token(10)], adopted)
    }

    func testAWindowLeftFlushWithTheTilesEdgeRestsInsideTheFrameAndStaysThereWhenTheTileResizes() throws {
        open(1 ... 1)
        float(10, size: CGSize(width: 300, height: 200))
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)

        let flush = CGRect(x: rect.minX, y: rect.minY, width: 300, height: 200)
        let adopted = try XCTUnwrap(engine.settleDesktopTilePointerMove(flush, for: token(10), in: workspaceId))
        let border = DesktopTileFrameGeometry.borderWidth
        XCTAssertEqual(adopted.minX, rect.minX + border, accuracy: 0.5)
        XCTAssertEqual(adopted.minY, rect.minY + border, accuracy: 0.5)

        // A wider tile, then a narrower one: the window never rests on or past the frame's line.
        for share in [0.5, 1.0 / 3.0] {
            tile?.width = .proportion(CGFloat(share))
            tile?.cachedWidth = 0
            let frame = try XCTUnwrap(layout()[token(10)])
            let current = try XCTUnwrap(tile?.renderedFrame)
            let inner = DesktopTileFrameGeometry.innerRect(tile: current)
            XCTAssertTrue(
                inner.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(frame) not inside \(inner) at \(share)"
            )
        }
    }

    func testAParkedTileParksItsWindows() throws {
        open(1 ... 3)
        float(10)
        var state = ViewportState()
        state.activeColumnIndex = 3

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

    // MARK: Adopting floating windows already on screen

    func testAFloatingWindowAlreadyInsideTheTileIsAdoptedWhereItIs() throws {
        sync([1])
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)
        let onScreen = CGRect(x: rect.minX + 40, y: rect.minY + 60, width: 300, height: 200)

        sync([1, 10], members: [10: onScreen])

        assertEqual(layout()[token(10)], onScreen)
        // Placed once: the next pass leaves it where it is.
        assertEqual(layout()[token(10)], onScreen)
    }

    func testAFloatingWindowCentredInsideTheTileButOverhangingIsPulledInAsLittleAsNeeded() throws {
        sync([1])
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)
        let overhanging = CGRect(x: rect.maxX - 200, y: rect.minY + 60, width: 300, height: 200)

        sync([1, 10], members: [10: overhanging])

        assertEqual(layout()[token(10)], CGRect(x: rect.maxX - 300, y: rect.minY + 60, width: 300, height: 200))
    }

    func testAFloatingWindowOutsideTheTileIsCentredInIt() throws {
        sync([1])
        _ = layout()
        let rect = try XCTUnwrap(tile?.renderedFrame)
        let elsewhere = CGRect(x: rect.maxX + 400, y: rect.minY + 60, width: 300, height: 200)

        sync([1, 10], members: [10: elsewhere])

        assertEqual(layout()[token(10)], CGRect(x: rect.midX - 150, y: rect.midY - 100, width: 300, height: 200))
    }

    // MARK: Mod+G

    func testFloatingAWindowMovesItIntoTheTileAndTilingItTakesItOutRightOfTheTile() {
        open(1 ... 3)
        sync([1, 2, 3, 4])
        XCTAssertEqual(order(), [[-1], [1], [2], [3], [4]])
        let size = CGSize(width: 500, height: 400)

        sync([1, 2, 3, 4], members: [2: offStrip(size), 4: offStrip(size)])

        XCTAssertEqual(order(), [[-1, 2, 4], [1], [3]])
        XCTAssertEqual(window(2).tileArrivalSize, size)

        sync([1, 2, 3, 4], members: [4: offStrip(size)])

        XCTAssertEqual(order(), [[-1, 4], [2], [1], [3]])
        let opening = CGFloat(engine.screenProfile(in: workspaceId).openingWidth.value)
        XCTAssertEqual(engine.findColumn(containing: window(2), in: workspaceId)?.width, .proportion(opening))
        XCTAssertNil(window(2).tileFrame)

        sync([1, 2, 3, 4])

        XCTAssertEqual(order(), [[-1], [4], [2], [1], [3]])
        XCTAssertNotNil(tile)
    }

    func testANewFloatingWindowJoinsTheTileOnSync() {
        open(1 ... 2)

        sync([1, 2, 9], members: [9: offStrip(CGSize(width: 300, height: 200))], focused: 1)

        XCTAssertEqual(order(), [[-1, 9], [1], [2]])
    }

    // MARK: Undo

    func testUndoBringsBackTheTilesPlaceAndWidthButNotWhereItsWindowsWereMoved() {
        open(1 ... 2)
        float(10)
        window(10).tileFrame = CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3)
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)

        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        let moved = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        window(10).tileFrame = moved
        XCTAssertEqual(order(), [[1], [-1, 10], [2]])

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[-1, 10], [1], [2]])
        XCTAssertEqual(tile?.width, .proportion(opening))
        XCTAssertEqual(window(10).tileFrame, moved)

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[1], [-1, 10], [2]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
    }

    func testUndoAndRedoKeepTheEmptyTileAndItsPlaceAndWidth() {
        sync([1, 2])
        let emptyTile = tile
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)

        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        XCTAssertEqual(order(), [[1], [-1], [2]])

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[-1], [1], [2]])
        XCTAssertEqual(tile?.width, .proportion(opening))
        XCTAssertTrue(tile === emptyTile)

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[1], [-1], [2]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
        XCTAssertTrue(tile === emptyTile)
    }

    func testUndoOfAStepTakenBeforeTheTileHadAWindowKeepsTheWindowInTheTile() {
        sync([1, 2])
        var state = ViewportState()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)
        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        engine.recordLayoutChange(in: workspaceId, since: before)
        sync([1, 2, 10], members: [10: offStrip()])

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[-1, 10], [1], [2]])
    }

    func testMovingAFloatingWindowInsideTheTileIsNotAnUndoStep() throws {
        open(1 ... 1)
        float(10)
        window(10).tileFrame = CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3)
        let before = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId, focused: nil))

        window(10).tileFrame = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)

        let after = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId, focused: nil))
        XCTAssertTrue(after.hasSameLayout(as: before))
    }

    // MARK: Re-tile all

    func testRetileAllOnTwoRowsLeavesTheEmptyTileInPlaceAndNeverPairsAcrossIt() {
        engine.screenProfile = ScreenProfile(kind: .large)
        sync([1, 2, 3])
        let root = engine.root(for: workspaceId)!
        root.insertChild(tile!, at: 2)
        tile?.width = .proportion(0.5)
        XCTAssertEqual(order(), [[1], [2], [-1], [3]])
        var memory = ScreenArrangementMemory()

        XCTAssertNotNil(memory.retile(on: nil, engine: engine, workspaceId: workspaceId, focused: nil))

        XCTAssertEqual(order(), [[2, 1], [-1], [3]])
        XCTAssertEqual(tile?.width, .proportion(0.5))
    }

    func testRetileAllOnOneRowLeavesTheEmptyTileInPlace() {
        engine.screenProfile = ScreenProfile(kind: .laptop)
        sync([1, 2, 3])
        let root = engine.root(for: workspaceId)!
        root.insertChild(tile!, at: 1)
        tile?.width = .proportion(0.5)
        var state = ViewportState()
        XCTAssertEqual(
            engine.shortcutMoveVertically(window(3), direction: .up, context: context, state: &state),
            .windowJoinedColumn
        )
        let stacked = order()[2]
        XCTAssertEqual(Set(stacked), [2, 3])
        XCTAssertEqual(order().count, 3)
        var memory = ScreenArrangementMemory()

        XCTAssertNotNil(memory.retile(on: nil, engine: engine, workspaceId: workspaceId, focused: nil))

        // Top to bottom becomes left to right (index 0 is the bottom of a column).
        XCTAssertEqual(order(), [[1], [-1]] + stacked.reversed().map { [$0] })
        XCTAssertEqual(tile?.width, .proportion(0.5))
    }
}
