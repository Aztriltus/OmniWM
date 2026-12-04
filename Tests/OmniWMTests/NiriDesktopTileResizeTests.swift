// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Dragging the left or right edge of the desktop tile's frame: the width follows the pointer, settles on the nearest
/// of the screen's widths its windows fit in, is one undo step, and Escape puts it back. On the owner's MacBook
/// display: 1,736 points wide, 6 points between windows, so 1/3 is 570.67 points, 1/2 is 859 and 2/3 is 1,147.33.
@MainActor
final class NiriDesktopTileResizeTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let gap: CGFloat = 6
    private lazy var engine: NiriLayoutEngine = {
        let engine = NiriLayoutEngine()
        engine.screenProfile = ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2))
        // These tests drag the tile up from the screen's narrowest width, where a tile the user left at 1/3 starts.
        engine.desktopTileMemory[.laptop] = DesktopTileMemory.Entry(width: ScreenFraction(1, 3))
        return engine
    }()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 9, windowId: id)
    }

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private var tile: NiriContainer {
        engine.desktopTile(in: workspaceId)!
    }

    private func points(_ share: CGFloat) -> CGFloat {
        (workingFrame.width - gap) * share - gap
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    /// Tiled windows 1 and 2, the tile first with floating window 10 in it.
    private func strip(memberMinimumWidth: CGFloat? = nil) -> ViewportState {
        engine.syncWindows(
            [1, 2, 10].map(token),
            in: workspaceId,
            selectedNodeId: nil,
            desktopTileMembers: [token(10): CGRect(x: -50_000, y: -50_000, width: 300, height: 200)]
        )
        if let memberMinimumWidth {
            engine.updateWindowConstraints(
                for: token(10),
                constraints: WindowSizeConstraints(
                    minSize: CGSize(width: memberMinimumWidth, height: 100), maxSize: .zero, isFixed: false
                ),
                in: workspaceId,
                motion: .disabled
            )
        }
        let state = ViewportState()
        layout(state)
        return state
    }

    private func layout(_ state: ViewportState) {
        _ = engine.calculateLayout(
            state: state, workspaceId: workspaceId, monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap), scale: 1, orientation: .horizontal
        )
    }

    private func drag(to x: CGFloat, state: inout ViewportState) {
        _ = engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: x, y: 500),
            monitorFrame: workingFrame,
            gaps: LayoutGaps(horizontal: gap, vertical: gap),
            viewportState: { mutate in mutate(&state) }
        )
    }

    func testTheRightEdgeFollowsThePointerAndSettlesOnTheNearestWidth() {
        var state = strip()
        XCTAssertEqual(tile.cachedWidth, points(1.0 / 3.0), accuracy: 0.01)
        let place = window(10).tileFrame

        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))
        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId), "the press selects the tile")
        drag(to: 575 + 250, state: &state)
        XCTAssertEqual(tile.cachedWidth, points(1.0 / 3.0) + 250, accuracy: 0.01)
        layout(state)
        XCTAssertEqual(window(10).tileFrame, place, "the window keeps its place while the tile moves")

        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))

        XCTAssertEqual(tile.width, .proportion(0.5), "820.67 points is nearest 1/2")
        XCTAssertEqual(tile.presetWidthIdx, 1)
        XCTAssertFalse(engine.isDesktopTileResizing(in: workspaceId))
    }

    func testTheTileNeverFollowsThePointerBelowTheNarrowestWidth() {
        var state = strip()
        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))

        drag(to: 100, state: &state)

        XCTAssertEqual(tile.cachedWidth, points(1.0 / 3.0), accuracy: 0.01)
    }

    func testAWideWindowKeepsTheSettledTileWideEnoughForIt() {
        // At its minimum the window needs 700 points (plus the frame's border): more than 1/3, less than 1/2.
        var state = strip(memberMinimumWidth: 700)
        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))
        drag(to: 585, state: &state)

        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))

        XCTAssertEqual(tile.width, .proportion(0.5), "1/3 is nearest but too narrow for the window")
    }

    func testWindowsArePulledInsideOnceTheTileSettlesNarrower() throws {
        var state = strip()
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile, wider: true, context: context, state: &state))
        layout(state)
        let inside = CGRect(x: 500, y: 100, width: 300, height: 200)
        window(10).tileFrame = inside
        tile.desktopTileValidatedSize = nil
        layout(state)
        XCTAssertEqual(window(10).tileFrame, inside)

        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 860, y: 500), focused: nil, context: context, state: &state
        ))
        drag(to: 860 - 300, state: &state)
        layout(state)
        XCTAssertEqual(window(10).tileFrame, inside, "no clamp while the edge moves")

        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))
        layout(state)

        XCTAssertEqual(tile.width, .proportion(CGFloat(ScreenFraction(1, 3).value)))
        let settled = try XCTUnwrap(window(10).tileFrame)
        XCTAssertLessThanOrEqual(settled.maxX, points(1.0 / 3.0) - DesktopTileFrameGeometry.borderWidth + 1, "on the pixel grid")
        XCTAssertLessThan(settled.maxX, inside.maxX)
        XCTAssertEqual(settled.width, 300)
    }

    func testTheLeftEdgeKeepsTheRightEdgeStill() throws {
        var state = strip()
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile, wider: true, context: context, state: &state))
        _ = engine.moveColumn(tile, direction: .right, context: context, state: &state)
        layout(state)
        let before = try XCTUnwrap(tile.renderedFrame)

        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .left, at: CGPoint(x: before.minX, y: 500), focused: nil, context: context, state: &state
        ))
        layout(state)
        XCTAssertEqual(try XCTUnwrap(tile.renderedFrame).maxX, before.maxX, accuracy: 0.5, "the press moves nothing")
        drag(to: before.minX - 120, state: &state)
        layout(state)

        let during = try XCTUnwrap(tile.renderedFrame)
        XCTAssertEqual(during.width, before.width + 120, accuracy: 0.5)
        XCTAssertEqual(during.maxX, before.maxX, accuracy: 0.5)
    }

    func testEscapePutsTheWidthBackAndRecordsNothing() {
        var state = strip()
        let width = tile.width
        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))
        drag(to: 575 + 400, state: &state)
        XCTAssertNotEqual(tile.width, width)

        XCTAssertTrue(engine.cancelDesktopTileResize(context: context, state: &state))
        layout(state)

        XCTAssertEqual(tile.width, width)
        XCTAssertEqual(tile.cachedWidth, points(1.0 / 3.0), accuracy: 0.01)
        XCTAssertFalse(engine.isDesktopTileResizing(in: workspaceId))
        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
    }

    func testOneDragIsOneUndoStep() {
        var state = strip()
        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))
        for x in stride(from: 600, through: 1_100, by: 50) {
            drag(to: CGFloat(x), state: &state)
            layout(state)
        }
        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))
        XCTAssertEqual(tile.width, .proportion(2.0 / 3.0))

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
        XCTAssertEqual(tile.width, .proportion(CGFloat(ScreenFraction(1, 3).value)))
        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil), "nothing else to undo")

        XCTAssertNotNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))
        XCTAssertEqual(tile.width, .proportion(2.0 / 3.0))
    }

    func testAnotherResizeInProgressBlocksTheDrag() {
        var state = strip()
        XCTAssertTrue(engine.beginDesktopTileResize(
            edge: .right, at: CGPoint(x: 575, y: 500), focused: nil, context: context, state: &state
        ))

        XCTAssertFalse(engine.beginDesktopTileResize(
            edge: .left, at: CGPoint(x: 0, y: 500), focused: nil, context: context, state: &state
        ))
    }
}
