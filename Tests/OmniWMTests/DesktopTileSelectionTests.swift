// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The desktop tile as the strip's selection: how it is chosen and lost, where the shortcuts go while it is chosen,
/// how a press on the frame panel is judged, and how the frame looks.
@MainActor
final class DesktopTileSelectionTests: XCTestCase {
    private let strip = WorkspaceDescriptor.ID()
    private let otherStrip = WorkspaceDescriptor.ID()

    private func selected() -> DesktopTileSelection {
        var selection = DesktopTileSelection()
        selection.apply(.tileSelected(strip))
        return selection
    }

    // MARK: Selecting and losing it

    func testClickingTheTileSelectsIt() {
        var selection = DesktopTileSelection()
        XCTAssertFalse(selection.isSelected(in: strip, activeColumnIsTile: true))

        XCTAssertTrue(selection.apply(.tileSelected(strip)))

        XCTAssertTrue(selection.isSelected(in: strip, activeColumnIsTile: true))
        XCTAssertFalse(selection.isSelected(in: otherStrip, activeColumnIsTile: true))
        XCTAssertFalse(selection.apply(.tileSelected(strip)), "a second click changes nothing")
    }

    func testFocusingOrPressingAnyWindowDeselectsIt() {
        var selection = selected()

        XCTAssertTrue(selection.apply(.windowFocused))

        XCTAssertFalse(selection.isSelected(in: strip, activeColumnIsTile: true))
        XCTAssertFalse(selection.apply(.windowFocused))
    }

    func testASwipeThatSettlesOnAnotherColumnDeselectsIt() {
        var selection = selected()

        XCTAssertFalse(selection.apply(.stripSettled(strip, onDesktopTile: true)), "settling on the tile keeps it")
        XCTAssertTrue(selection.isSelected(in: strip, activeColumnIsTile: true))
        XCTAssertFalse(selection.apply(.stripSettled(otherStrip, onDesktopTile: false)), "another strip's swipe")
        XCTAssertTrue(selection.isSelected(in: strip, activeColumnIsTile: true))

        XCTAssertTrue(selection.apply(.stripSettled(strip, onDesktopTile: false)))

        XCTAssertFalse(selection.isSelected(in: strip, activeColumnIsTile: true))
        selection.apply(.stripSettled(strip, onDesktopTile: true))
        XCTAssertFalse(selection.isSelected(in: strip, activeColumnIsTile: true), "swiping back does not reselect it")
    }

    func testTheTileIsNoLongerSelectedOnceTheStripsActiveColumnIsAnother() {
        XCTAssertFalse(selected().isSelected(in: strip, activeColumnIsTile: false))
    }

    // MARK: Overview

    func testOverviewOpensOnTheSelectedTileElseOnTheFocusedWindow() {
        let window = WindowHandle(id: WindowToken(pid: 71_001, windowId: 71_001))

        XCTAssertEqual(
            OverviewSelection.opening(selectedDesktopTile: strip, focusedWindow: window), .desktopTile(strip)
        )
        XCTAssertEqual(OverviewSelection.opening(selectedDesktopTile: nil, focusedWindow: window), .window(window))
        XCTAssertNil(OverviewSelection.opening(selectedDesktopTile: nil, focusedWindow: nil))
    }

    func testPickingInOverviewSelectsTheTileOrTakesTheSelectionOff() throws {
        let window = WindowHandle(id: WindowToken(pid: 71_002, windowId: 71_002))
        var selection = DesktopTileSelection()

        try selection.apply(XCTUnwrap(OverviewSelection.desktopTile(strip).stripSelectionEvent))
        XCTAssertTrue(selection.isSelected(in: strip, activeColumnIsTile: true))

        try selection.apply(XCTUnwrap(OverviewSelection.window(window).stripSelectionEvent))
        XCTAssertFalse(selection.isSelected(in: strip, activeColumnIsTile: true))

        XCTAssertNil(OverviewSelection.workspace(strip).stripSelectionEvent)
    }

    // MARK: Shortcuts

    func testWhileTheTileIsSelectedTheWidthMoveAndUndoKeysActOnIt() {
        XCTAssertEqual(DesktopTileShortcutRoute.route(.wider), .tile(.stepWidth(wider: true)))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.narrower), .tile(.stepWidth(wider: false)))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.fullWidth), .tile(.toggleFullWidth))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.moveLeft), .tile(.move(.left)))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.moveRight), .tile(.move(.right)))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.undo), .history(.undo))
        XCTAssertEqual(DesktopTileShortcutRoute.route(.redo), .history(.redo))
    }

    func testMoveUpAndDownTabsFullscreenAndFloatDoNothingToTheTile() {
        for action in [ShortcutAction.moveUp, .moveDown, .tabs, .fullscreen, .float] {
            XCTAssertEqual(DesktopTileShortcutRoute.route(action), .ignored, action.rawValue)
        }
        XCTAssertEqual(DesktopTileShortcutRoute.route(.overview), .unchanged)
    }

    func testEveryShortcutHasARoute() {
        let routed = ShortcutAction.allCases.filter { DesktopTileShortcutRoute.route($0) != .unchanged }
        XCTAssertEqual(routed.count, ShortcutAction.allCases.count - 1, "only Overview runs as usual")
    }

    // MARK: Presses on the frame

    func testAPressInsideTheTileOrOnItsLineOrEdgeIsCaughtAndOneOutsideIsNot() {
        let frame = CGRect(x: 100, y: 50, width: 400, height: 600)
        let line = DesktopTileFrameGeometry.outerLineWidth
        let grab = DesktopTileFrameGeometry.edgeGrabWidth

        XCTAssertTrue(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 300, y: 350), frame: frame))
        XCTAssertTrue(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 100, y: 50), frame: frame))
        XCTAssertTrue(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 100 - line / 2, y: 300), frame: frame))
        XCTAssertTrue(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 100 - grab, y: 300), frame: frame))

        XCTAssertFalse(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 100 - grab - 1, y: 300), frame: frame))
        XCTAssertFalse(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 520, y: 300), frame: frame))
        XCTAssertFalse(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 300, y: 700), frame: frame))
        XCTAssertFalse(DesktopTileFrameGeometry.catchesClick(at: CGPoint(x: 300, y: 350), frame: .null))
    }

    // MARK: Look

    func testTheSelectedFrameIsTheAccentColourAtTwoPointsAndNothingElseChanges() {
        for (reduce, contrast) in [(false, false), (true, false), (false, true)] {
            let resting = DesktopTileFrameStyle.resolved(reduceTransparency: reduce, increaseContrast: contrast)
            let chosen = DesktopTileFrameStyle.resolved(
                reduceTransparency: reduce, increaseContrast: contrast, isSelected: true
            )

            XCTAssertEqual(resting.lineColor, .white)
            XCTAssertEqual(resting.lineWidth, 1)
            XCTAssertEqual(chosen.lineColor, .accent)
            XCTAssertEqual(chosen.lineWidth, 2)
            XCTAssertEqual(chosen.lineOpacity, 1)
            XCTAssertEqual(chosen.outerLineOpacity, resting.outerLineOpacity, "the outer line stays as it was")
        }
        XCTAssertLessThanOrEqual(DesktopTileFrameStyle.selectionTransition, 0.2)
    }
}
