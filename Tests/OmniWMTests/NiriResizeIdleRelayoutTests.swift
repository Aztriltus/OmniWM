// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Edge drags with the layout handler's idle relayout passes run between every two pointer moves, as they are in the
/// app whenever a window reports a frame change mid-drag. On the owner's MacBook (1,736 points wide, 6 between
/// windows) a right-edge drag that grew the empty desktop tile scrolled the strip left on every move, so the frame
/// seemed not to move while the tile grew off the screen's left edge (reported 2026-12-04): the strip was being kept
/// on the tiled window focused before the press. Only the drag may move the strip while an edge is dragged.
@MainActor
final class NiriResizeIdleRelayoutTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 1_736, height: 1_088)
    private let gap: CGFloat = 6
    private lazy var engine: NiriLayoutEngine = {
        let engine = NiriLayoutEngine()
        engine.screenProfile = ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2))
        engine.desktopTileMemory[.laptop] = DesktopTileMemory.Entry(width: ScreenFraction(1, 2))
        return engine
    }()

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 11, windowId: id)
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

    /// The empty tile at 1/2, then one tiled window per share in `shares`, the tile first unless `tileIndex` says.
    private func strip(_ shares: [CGFloat], tileIndex: Int = 0) -> ViewportState {
        let ids = Array(1 ... shares.count)
        engine.syncWindows(ids.map(token), in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])
        for (id, share) in zip(ids, shares) {
            engine.findColumn(containing: window(id), in: workspaceId)!.width = .proportion(share)
        }
        var state = ViewportState()
        for _ in 0 ..< tileIndex {
            _ = engine.moveColumn(tile, direction: .right, context: context, state: &state)
        }
        for column in engine.columns(in: workspaceId) {
            column.cachedWidth = 0
        }
        engine.resolvePrimaryContainerSpans(in: workspaceId, workingFrame: workingFrame, gaps: gap, orientation: .horizontal)
        return state
    }

    private func layout(_ state: ViewportState) {
        _ = engine.calculateLayout(
            state: state, workspaceId: workspaceId, monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap), scale: 1, orientation: .horizontal
        )
    }

    private func columnIndex(_ column: NiriContainer) -> Int {
        engine.columns(in: workspaceId).firstIndex { $0 === column }!
    }

    /// Puts the screen's left edge at `start` on the strip with column `index` active, nothing moving.
    private func view(_ state: inout ViewportState, start: CGFloat, active index: Int) {
        state.activeColumnIndex = index
        state.jumpOffset(to: start - engine.columnX(at: index, columns: engine.columns(in: workspaceId), gaps: gap))
    }

    private func viewStart(_ state: ViewportState) -> CGFloat {
        engine.columnX(at: state.activeColumnIndex, columns: engine.columns(in: workspaceId), gaps: gap)
            + state.viewOffset
    }

    /// Selects window `id` where the strip stands, as a click on a partly shown window leaves it.
    private func selectInPlace(_ id: Int, _ state: inout ViewportState) {
        let start = viewStart(state)
        state.selectedNodeId = window(id).id
        view(&state, start: start, active: columnIndex(engine.findColumn(containing: window(id), in: workspaceId)!))
    }

    /// What the layout handler does between moves (`NiriLayoutHandler.resolveSelection`): pick a window when none is
    /// selected (window `focused` is the one macOS reports focused), then scroll the selection into view and settle.
    private func idlePasses(_ state: inout ViewportState, focused: Int?) {
        if let fallback = engine.idleFallbackSelection(
            state: state,
            shownTokens: engine.root(for: workspaceId)!.allWindows.map(\.token),
            preferredFocusToken: focused.map(token),
            in: workspaceId
        ) {
            state.selectedNodeId = fallback
        }
        engine.resolvePrimaryContainerSpans(in: workspaceId, workingFrame: workingFrame, gaps: gap, orientation: .horizontal)
        _ = engine.reconcileIdleViewport(.init(scrollsSelection: true, settles: true), context: context, state: &state)
    }

    private func move(to location: CGPoint, _ state: inout ViewportState) {
        _ = engine.interactiveResizeUpdate(
            currentLocation: location,
            monitorFrame: workingFrame,
            gaps: LayoutGaps(horizontal: gap, vertical: gap),
            viewportState: { mutate in mutate(&state) }
        )
    }

    private func tileFrame(_ state: ViewportState) throws -> CGRect {
        layout(state)
        return try XCTUnwrap(tile.renderedFrame)
    }

    // MARK: The desktop tile

    /// The owner's case: the empty tile first at 1/2 (859 points), a 2/3 window after it, that window selected before
    /// the press, the right edge dragged 740 points to the right.
    func testGrowingTheEmptyTileFromItsRightEdgeKeepsItsLeftEdgeStillAndTheTileSelected() throws {
        var state = strip([2.0 / 3.0])
        view(&state, start: -gap, active: 0)
        selectInPlace(1, &state)
        let before = try tileFrame(state)
        XCTAssertEqual(before.width, points(0.5), accuracy: 0.5)
        XCTAssertEqual(engine.columns(in: workspaceId)[1].cachedWidth, points(2.0 / 3.0), accuracy: 0.5)

        var selection = DesktopTileSelection()
        let press = CGPoint(x: before.maxX - 1, y: 400)
        XCTAssertTrue(engine.beginDesktopTileResize(edge: .right, at: press, focused: token(1), context: context, state: &state))
        selection.apply(.tileSelected(workspaceId))
        XCTAssertEqual(try tileFrame(state), before, "the press moves nothing")

        for dx: CGFloat in [40, 120, 280, 420, 561, 600, 680, 740] {
            move(to: CGPoint(x: press.x + dx, y: 400), &state)
            // macOS still reports window 1 focused. Focus recovery after a scheduled relayout
            // (`WMController.ensureFocusedTokenValid`) handed it back to the strip as its selection; the next relayout
            // then scrolled it into view, flush right, which is what the owner saw (the tile's right edge stuck at 577).
            state.selectedNodeId = window(1).id
            idlePasses(&state, focused: 1)
            let frame = try tileFrame(state)
            XCTAssertEqual(frame.minX, before.minX, accuracy: 0.01, "the left edge stays put at +\(dx)")
            XCTAssertEqual(frame.width, before.width + dx, accuracy: 0.01, "the right edge follows the pointer")
        }

        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))
        for _ in 0 ..< 3 {
            idlePasses(&state, focused: 1)
        }
        XCTAssertEqual(tile.width, .proportion(1), "1,599 points is nearest full width")
        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId), "the tile is still the active column")
        XCTAssertNil(state.selectedNodeId, "the empty tile, not window 1, is selected")
        XCTAssertTrue(selection.isSelected(
            in: workspaceId, activeColumnIsTile: engine.isDesktopTileActive(state: state, in: workspaceId)
        ))
        let settled = try tileFrame(state)
        XCTAssertEqual(settled.minX, before.minX, accuracy: 0.5, "the tile rests where its left edge was, fully shown")
        XCTAssertEqual(settled.width, points(1), accuracy: 0.5)
    }

    /// The mirror: the tile second, between a 1/3 and a 2/3 window, its left edge dragged 400 points to the left.
    func testGrowingATileThatIsNotFirstFromItsLeftEdgeKeepsItsRightEdgeStill() throws {
        var state = strip([1.0 / 3.0, 2.0 / 3.0], tileIndex: 1)
        XCTAssertEqual(columnIndex(tile), 1)
        view(&state, start: -gap, active: 0)
        selectInPlace(2, &state)
        let before = try tileFrame(state)
        XCTAssertGreaterThan(before.minX, 500)

        let press = CGPoint(x: before.minX + 1, y: 400)
        XCTAssertTrue(engine.beginDesktopTileResize(edge: .left, at: press, focused: token(2), context: context, state: &state))
        for dx: CGFloat in [-50, -150, -300, -400] {
            move(to: CGPoint(x: press.x + dx, y: 400), &state)
            state.selectedNodeId = window(2).id
            idlePasses(&state, focused: 2)
            let frame = try tileFrame(state)
            XCTAssertEqual(frame.maxX, before.maxX, accuracy: 0.01, "the right edge stays put at \(dx)")
            XCTAssertEqual(frame.minX, before.minX + dx, accuracy: 0.01, "the left edge follows the pointer")
        }

        XCTAssertTrue(engine.endDesktopTileResize(context: context, state: &state))
        for _ in 0 ..< 3 {
            idlePasses(&state, focused: 2)
        }
        XCTAssertEqual(tile.width, .proportion(CGFloat(ScreenFraction(2, 3).value)), "1,259 points is nearest 2/3")
        XCTAssertTrue(engine.isDesktopTileActive(state: state, in: workspaceId))
        XCTAssertNil(state.selectedNodeId)
        let settled = try tileFrame(state)
        XCTAssertEqual(settled.maxX, before.maxX, accuracy: 0.5, "the release keeps the right edge")
        XCTAssertGreaterThanOrEqual(settled.minX, workingFrame.minX - 0.5, "the whole tile is on screen")
    }

    // MARK: An ordinary column

    func testGrowingATiledColumnFromItsRightEdgeKeepsItsLeftEdgeStill() throws {
        var state = strip([1.0 / 3.0, 1.0 / 3.0])
        view(&state, start: -gap, active: 0)
        selectInPlace(1, &state)
        layout(state)
        let before = try XCTUnwrap(window(1).renderedFrame)
        XCTAssertGreaterThan(before.minX, 800, "window 1 sits right of the tile")

        let press = CGPoint(x: before.maxX - 1, y: 400)
        XCTAssertTrue(engine.interactiveResizeBegin(
            windowId: window(1).id, edges: .right, startLocation: press, in: workspaceId, orientation: .horizontal,
            viewOffset: state.viewOffset
        ))
        for dx: CGFloat in [100, 300, 500, 700] {
            move(to: CGPoint(x: press.x + dx, y: 400), &state)
            idlePasses(&state, focused: 1)
            layout(state)
            let frame = try XCTUnwrap(window(1).renderedFrame)
            XCTAssertEqual(frame.minX, before.minX, accuracy: 0.01, "the left edge stays put at +\(dx)")
            XCTAssertEqual(frame.width, before.width + dx, accuracy: 0.01, "the right edge follows the pointer")
        }
        XCTAssertGreaterThan(try XCTUnwrap(window(1).renderedFrame).maxX, workingFrame.maxX, "grown past the screen")
        engine.interactiveResizeEnd(motion: .disabled, state: &state, workingFrame: workingFrame, gaps: gap)
    }

    // MARK: Resting on the empty tile

    /// With the empty tile selected, idle relayouts leave the strip at whatever place it rests: flush left, centred,
    /// flush right, or free between places. No window is picked in its stead.
    func testAnEmptySelectedTileHoldsEveryRestingPlaceAcrossIdleRelayouts() throws {
        var state = strip([1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0], tileIndex: 1)
        let index = columnIndex(tile)
        let position = engine.columnX(at: index, columns: engine.columns(in: workspaceId), gaps: gap)
        let span = tile.cachedWidth
        let places: [(StripRest.Kind, CGFloat)] = [
            (.leading, position - gap),
            (.centred, position - (workingFrame.width - span) / 2),
            (.trailing, position + span + gap - workingFrame.width),
            (.free, position - (workingFrame.width - span) / 2 + 90)
        ]
        for (kind, start) in places {
            XCTAssertTrue(engine.selectDesktopTile(context: context, state: &state))
            view(&state, start: start, active: index)
            state.noteRest(kind)
            let before = try tileFrame(state)
            for _ in 0 ..< 3 {
                idlePasses(&state, focused: 1)
            }
            XCTAssertNil(state.selectedNodeId, "\(kind): no window is picked")
            XCTAssertEqual(state.activeColumnIndex, index, "\(kind): the tile stays active")
            XCTAssertEqual(viewStart(state), start, accuracy: 0.01, "\(kind): the strip stays")
            XCTAssertEqual(try tileFrame(state), before, "\(kind)")
        }
    }
}
