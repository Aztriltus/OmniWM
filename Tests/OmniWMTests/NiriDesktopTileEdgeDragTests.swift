// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Dragging an edge of the desktop tile's frame when the tile is the first column, as on the owner's MacBook (1,736
/// points wide, 6 between windows; one half is 859 points): the tile at one half from the screen's left edge, tiled
/// windows 1 and 2 after it, window 1 focused. Reported on 2026-12-04: the drag left the frame where it was, and the
/// tile turned out to be full width, grown off the screen's left edge.
@MainActor
final class NiriDesktopTileEdgeDragTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let gap: CGFloat = 6
    private lazy var engine: NiriLayoutEngine = {
        let engine = NiriLayoutEngine()
        engine.screenProfile = ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2))
        engine.desktopTileMemory[.laptop] = DesktopTileMemory.Entry(width: ScreenFraction(1, 2))
        return engine
    }()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 9, windowId: id)
    }

    private var tile: NiriContainer {
        engine.desktopTile(in: workspaceId)!
    }

    private var tileOnScreen: CGRect {
        get throws { try XCTUnwrap(tile.renderedFrame) }
    }

    private func points(_ share: CGFloat) -> CGFloat {
        (workingFrame.width - gap) * share - gap
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    private func strip() throws -> ViewportState {
        engine.syncWindows(
            [1, 2, 10].map(token),
            in: workspaceId,
            selectedNodeId: nil,
            desktopTileMembers: [token(10): CGRect(x: -50_000, y: -50_000, width: 300, height: 200)]
        )
        var state = ViewportState()
        layout(state)
        let focused = try XCTUnwrap(engine.findNode(for: token(1), in: workspaceId))
        engine.ensureSelectionVisible(node: focused, context: context, state: &state)
        state.selectedNodeId = focused.id
        layout(state)
        XCTAssertEqual(try tileOnScreen.minX, 0, "the tile starts at the screen's left edge")
        XCTAssertEqual(try tileOnScreen.width, points(0.5), accuracy: 0.5)
        return state
    }

    private func layout(_ state: ViewportState) {
        _ = engine.calculateLayout(
            state: state, workspaceId: workspaceId, monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap), scale: 1, orientation: .horizontal
        )
    }

    /// Presses `edge` where the frame draws it, then moves the pointer to each of `xs` (screen points), laying the
    /// strip out after each step as the frame does.
    private func drag(
        _ edge: DesktopTileFrameEdge,
        through xs: [CGFloat],
        state: inout ViewportState,
        afterEach check: (CGRect) throws -> Void = { _ in }
    ) throws {
        let before = try tileOnScreen
        let pressX = edge == .left ? before.minX + 2 : before.maxX - 2
        var session = DesktopTileEdgeDragSession()
        guard case let .began(grabbed, press)? = session.press(
            atScreenPoint: CGPoint(x: pressX, y: 500), screenFrame: before
        ) else { return XCTFail("the press grabs no edge") }
        XCTAssertEqual(grabbed, edge)
        XCTAssertTrue(engine.beginDesktopTileResize(edge: grabbed, at: press, focused: nil, context: context, state: &state))
        layout(state)
        XCTAssertEqual(try tileOnScreen, before, "the press moves nothing")
        for x in xs {
            guard case let .moved(point)? = session.sample(atScreenPoint: CGPoint(x: pressX + x, y: 500), buttonDown: true)
            else { return XCTFail("no move") }
            _ = engine.interactiveResizeUpdate(
                currentLocation: point,
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: gap, vertical: gap),
                viewportState: { mutate in mutate(&state) }
            )
            layout(state)
            try check(tileOnScreen)
        }
        XCTAssertEqual(session.end(cancelled: false), .ended)
        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))
        layout(state)
    }

    // MARK: Right edge

    func testTheRightEdgeMovesAndTheLeftEdgeStaysPut() throws {
        var state = try strip()
        var widths: [CGFloat] = []
        try drag(.right, through: [40, 100, 160, 60, -100], state: &state) { frame in
            XCTAssertEqual(frame.minX, 0, accuracy: 0.5, "the left edge stays where it is on screen")
            widths.append(frame.width)
        }
        XCTAssertEqual(widths, [899, 959, 1_019, 919, 759].map { CGFloat($0) })
    }

    func testARightEdgeDragOf100PointsSettlesOnOneHalf() throws {
        var state = try strip()
        try drag(.right, through: [100], state: &state)

        XCTAssertEqual(tile.width, .proportion(0.5), "959 points is nearest one half, not full width")
        XCTAssertFalse(tile.isFullWidth)
        XCTAssertEqual(try tileOnScreen.minX, 0)
        XCTAssertEqual(try tileOnScreen.width, points(0.5), accuracy: 0.5)
    }

    func testARightEdgeDragOfMinus100PointsSettlesOnOneHalf() throws {
        var state = try strip()
        try drag(.right, through: [-100], state: &state)

        XCTAssertEqual(tile.width, .proportion(0.5), "759 points is nearest one half")
        XCTAssertEqual(try tileOnScreen.minX, 0)
    }

    // MARK: Left edge

    func testTheLeftEdgeAtTheScreensEdgeGrowsTheTileVisibly() throws {
        var state = try strip()
        let before = try tileOnScreen
        try drag(.left, through: [-40, -100], state: &state) { frame in
            XCTAssertEqual(frame.minX, 0, accuracy: 0.5, "the left edge cannot go further: it stays on screen")
            XCTAssertGreaterThan(frame.maxX, before.maxX, "the right edge shows the growth")
        }
        XCTAssertEqual(tile.width, .proportion(0.5), "959 points is nearest one half, not full width")
        XCTAssertEqual(try tileOnScreen, before, "the strip rests with the whole tile on screen")
    }

    func testTheLeftEdgeMovesAndTheRightEdgeStaysPut() throws {
        var state = try strip()
        let before = try tileOnScreen
        try drag(.left, through: [100, 200, 220], state: &state) { frame in
            XCTAssertEqual(frame.maxX, before.maxX, accuracy: 0.5, "the right edge stays where it is on screen")
        }
        XCTAssertEqual(tile.width, .proportion(CGFloat(ScreenFraction(1, 3).value)), "639 points is nearest one third")
        let settled = try tileOnScreen
        XCTAssertGreaterThanOrEqual(settled.minX, 0)
        XCTAssertLessThanOrEqual(settled.maxX, workingFrame.maxX)
    }

    func testALeftEdgeDragOfMinus100PointsFromInsideTheScreenSettlesOnOneHalfFullyShown() throws {
        var state = try strip()
        // The tile second, its left edge well inside the screen.
        _ = engine.moveColumn(tile, direction: .right, context: context, state: &state)
        layout(state)
        let before = try tileOnScreen
        XCTAssertGreaterThan(before.minX, 100)
        try drag(.left, through: [-100], state: &state) { frame in
            XCTAssertEqual(frame.maxX, before.maxX, accuracy: 0.5)
            XCTAssertEqual(frame.minX, before.minX - 100, accuracy: 0.5)
        }
        XCTAssertEqual(tile.width, .proportion(0.5))
        let settled = try tileOnScreen
        XCTAssertGreaterThanOrEqual(settled.minX, 0)
        XCTAssertLessThanOrEqual(settled.maxX, workingFrame.maxX)
    }

    // MARK: Every exit clears the resize

    func testEveryExitClearsTheResize() throws {
        var state = try strip()
        let press = CGPoint(x: 857, y: 500)

        XCTAssertTrue(engine.beginDesktopTileResize(edge: .right, at: press, focused: nil, context: context, state: &state))
        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state), "release")
        XCTAssertFalse(engine.isDesktopTileResizing(in: workspaceId))
        XCTAssertNil(engine.interactiveResize)

        XCTAssertTrue(engine.beginDesktopTileResize(edge: .right, at: press, focused: nil, context: context, state: &state))
        XCTAssertTrue(engine.cancelDesktopTileResize(context: context, state: &state), "Escape, or the frame hidden")
        XCTAssertNil(engine.interactiveResize)

        XCTAssertTrue(engine.beginDesktopTileResize(edge: .right, at: press, focused: nil, context: context, state: &state))
        engine.clearInteractiveResize()
        XCTAssertNil(engine.interactiveResize, "the handler's fallback when the drag is already gone")

        XCTAssertFalse(engine.endDesktopTileResize(context: context, state: &state), "a second end finds nothing")
        XCTAssertTrue(engine.beginDesktopTileResize(edge: .left, at: CGPoint(x: 2, y: 500), focused: nil, context: context, state: &state), "a new drag can start")
    }

    // MARK: The arithmetic

    func testLeadingEdgeOffset() {
        XCTAssertEqual(DesktopTileResizeViewport.leadingEdgeOffset(original: -300, growth: 100), -200, "left edge moves left")
        XCTAssertEqual(DesktopTileResizeViewport.leadingEdgeOffset(original: -300, growth: 500), 0, "stops at the screen's left")
        XCTAssertEqual(DesktopTileResizeViewport.leadingEdgeOffset(original: 0, growth: 100), 0, "already there")
        XCTAssertEqual(DesktopTileResizeViewport.leadingEdgeOffset(original: 0, growth: -100), -100, "shrinking moves it right")
        XCTAssertEqual(DesktopTileResizeViewport.leadingEdgeOffset(original: 50, growth: 30), 50, "never further off")
    }

    func testSettledOffset() {
        XCTAssertEqual(DesktopTileResizeViewport.settledOffset(-100, span: 859, viewSpan: 1_736), -100, "on screen")
        XCTAssertEqual(DesktopTileResizeViewport.settledOffset(865, span: 1_724, viewSpan: 1_736), 0, "past the left")
        XCTAssertEqual(DesktopTileResizeViewport.settledOffset(-1_000, span: 859, viewSpan: 1_736), 859 - 1_736, "past the right")
        XCTAssertEqual(DesktopTileResizeViewport.settledOffset(500, span: 2_000, viewSpan: 1_736), 500, "cannot fit")
    }
}
