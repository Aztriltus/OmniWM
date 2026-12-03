// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The Shift+arrow rules, at the engine, and settling columns after a screen's divisions change.
@MainActor
final class NiriShortcutMoveTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 1200, height: 900)

    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        var windows: [NiriWindow]
        var state: ViewportState

        var context: NiriInteractionContext {
            NiriInteractionContext(
                workspaceId: workspaceId,
                motion: .disabled,
                workingFrame: CGRect(x: 0, y: 0, width: 1200, height: 900),
                gaps: 0,
                orientation: .horizontal
            )
        }

        /// Each column's windows by test number, bottom row first.
        var arrangement: [[Int]] {
            engine.columns(in: workspaceId).map { column in
                column.windowNodes.map { node in windows.firstIndex { $0 === node }! + 1 }
            }
        }

        func window(_ number: Int) -> NiriWindow {
            windows[number - 1]
        }
    }

    private func makeFixture(columns count: Int, profile: ScreenProfile = .testing([2, 3])) -> Fixture {
        let engine = NiriLayoutEngine()
        engine.screenProfile = profile
        let workspaceId = WorkspaceDescriptor.ID()
        let monitor = Monitor(
            id: Monitor.ID(displayId: 71), displayId: 71,
            frame: frame, visibleFrame: frame, hasNotch: false, name: "Shortcut display"
        )
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: monitor)], orientations: [monitor.id: .horizontal]
        )
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = profile
        engine.updateMonitorSettings(settings, for: monitor.id)
        var windows: [NiriWindow] = []
        for index in 0 ..< count {
            windows.append(engine.addWindow(
                token: WindowToken(pid: 710, windowId: index + 1),
                to: workspaceId,
                afterSelection: windows.last?.id
            ))
        }
        var fixture = Fixture(
            engine: engine, workspaceId: workspaceId, windows: windows,
            state: ViewportState(selectedNodeId: windows.first?.id)
        )
        layout(&fixture)
        return fixture
    }

    private func layout(_ fixture: inout Fixture) {
        _ = fixture.engine.calculateLayout(
            state: fixture.state, workspaceId: fixture.workspaceId, monitorFrame: frame,
            gaps: (0, 0), orientation: .horizontal
        )
    }

    private func moveVertically(_ number: Int, _ direction: Direction, in fixture: inout Fixture) -> NiriShortcutMove? {
        let result = fixture.engine.shortcutMoveVertically(
            fixture.window(number), direction: direction, context: fixture.context, state: &fixture.state
        )
        layout(&fixture)
        return result
    }

    private func moveSideways(_ number: Int, _ direction: Direction, in fixture: inout Fixture) -> NiriShortcutMove? {
        let result = fixture.engine.shortcutMoveSideways(
            fixture.window(number), direction: direction, context: fixture.context, state: &fixture.state
        )
        layout(&fixture)
        return result
    }

    // MARK: Shift+Left / Shift+Right

    func testALoneWindowMovesItsColumn() {
        var fixture = makeFixture(columns: 3)
        XCTAssertEqual(fixture.arrangement, [[1], [2], [3]])

        XCTAssertEqual(moveSideways(2, .left, in: &fixture), .columnMoved)
        XCTAssertEqual(fixture.arrangement, [[2], [1], [3]])

        XCTAssertEqual(moveSideways(2, .right, in: &fixture), .columnMoved)
        XCTAssertEqual(fixture.arrangement, [[1], [2], [3]])
    }

    func testASharedWindowLeavesForANewColumnOnThatSide() {
        var fixture = makeFixture(columns: 3)
        XCTAssertEqual(moveVertically(2, .up, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(fixture.arrangement, [[1, 2], [3]])

        XCTAssertEqual(moveSideways(2, .right, in: &fixture), .windowExpelled)
        XCTAssertEqual(fixture.arrangement, [[1], [2], [3]])

        XCTAssertEqual(moveVertically(2, .up, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(moveSideways(2, .left, in: &fixture), .windowExpelled)
        XCTAssertEqual(fixture.arrangement, [[2], [1], [3]])
    }

    func testALoneWindowAtTheEndStaysPut() {
        var fixture = makeFixture(columns: 2)
        XCTAssertNil(moveSideways(1, .left, in: &fixture))
        XCTAssertEqual(fixture.arrangement, [[1], [2]])
    }

    // MARK: Shift+Up / Shift+Down

    func testALoneWindowJoinsTheColumnOnItsLeftAtTheTopForUp() {
        var fixture = makeFixture(columns: 3)
        XCTAssertEqual(moveVertically(2, .up, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(moveVertically(3, .up, in: &fixture), .windowJoinedColumn)
        // Index 0 is the bottom row, so the last window joined is on top.
        XCTAssertEqual(fixture.arrangement, [[1, 2, 3]])
    }

    func testALoneWindowJoinsTheColumnOnItsLeftAtTheBottomForDown() {
        var fixture = makeFixture(columns: 3)
        XCTAssertEqual(moveVertically(2, .down, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(moveVertically(3, .down, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(fixture.arrangement, [[3, 2, 1]])
    }

    func testWithNoColumnOnTheLeftItJoinsTheOneOnTheRight() {
        var fixture = makeFixture(columns: 2)
        XCTAssertEqual(moveVertically(1, .up, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(fixture.arrangement, [[2, 1]])
    }

    func testASharedWindowMovesWithinItsColumn() {
        var fixture = makeFixture(columns: 2)
        XCTAssertEqual(moveVertically(2, .up, in: &fixture), .windowJoinedColumn)
        XCTAssertEqual(fixture.arrangement, [[1, 2]])

        XCTAssertEqual(moveVertically(2, .down, in: &fixture), .windowMovedInColumn)
        XCTAssertEqual(fixture.arrangement, [[2, 1]])

        XCTAssertNil(moveVertically(2, .down, in: &fixture), "Already the bottom row")
        XCTAssertEqual(moveVertically(2, .up, in: &fixture), .windowMovedInColumn)
        XCTAssertEqual(fixture.arrangement, [[1, 2]])
    }

    func testTheOnlyWindowHasNowhereToGo() {
        var fixture = makeFixture(columns: 1)
        XCTAssertNil(moveVertically(1, .up, in: &fixture))
        XCTAssertNil(moveSideways(1, .right, in: &fixture))
    }

    // MARK: Divisions change

    func testColumnsOnAWidthThatIsTurnedOffSettleOnTheNearestRemainingWidth() throws {
        let quarters = ScreenProfile.testing([2, 3, 4], opening: ScreenFraction(1, 4))
        var fixture = makeFixture(columns: 3, profile: quarters)
        let columns = fixture.engine.columns(in: fixture.workspaceId)
        columns[0].width = .proportion(0.25)
        columns[1].width = .proportion(0.75)
        columns[2].width = .proportion(0.5)
        columns[2].isFullWidth = false
        layout(&fixture)

        let halvesAndThirds = ScreenProfile.testing([2, 3])
        var settings = fixture.engine.globalResolvedSettings()
        settings.screenProfile = halvesAndThirds
        fixture.engine.screenProfile = halvesAndThirds
        let monitorId = Monitor.ID(displayId: 71)
        fixture.engine.updateMonitorSettings(settings, for: monitorId)

        XCTAssertTrue(fixture.engine.snapColumnsToProfileWidths(context: fixture.context, state: &fixture.state))
        XCTAssertEqual(columns[0].width, .proportion(1.0 / 3.0))
        XCTAssertEqual(columns[1].width, .proportion(2.0 / 3.0))
        XCTAssertEqual(columns[2].width, .proportion(0.5), "Still offered, left alone")

        XCTAssertFalse(fixture.engine.snapColumnsToProfileWidths(context: fixture.context, state: &fixture.state))
    }

    func testAFullWidthColumnStaysFullWidth() {
        var fixture = makeFixture(columns: 2, profile: .testing([4]))
        let column = fixture.engine.columns(in: fixture.workspaceId)[0]
        fixture.engine.toggleContainerFullPrimarySpan(column, context: fixture.context, state: &fixture.state)
        layout(&fixture)
        XCTAssertTrue(column.isFullWidth)

        _ = fixture.engine.snapColumnsToProfileWidths(context: fixture.context, state: &fixture.state)

        XCTAssertTrue(column.isFullWidth)
    }

    private func offer(_ profile: ScreenProfile, to fixture: Fixture) {
        var settings = fixture.engine.globalResolvedSettings()
        settings.screenProfile = profile
        fixture.engine.screenProfile = profile
        fixture.engine.updateMonitorSettings(settings, for: Monitor.ID(displayId: 71))
    }

    func testAFullWidthColumnsRememberedWidthIsSettledToo() {
        var fixture = makeFixture(columns: 2, profile: .testing([2, 3, 4], opening: ScreenFraction(1, 4)))
        let column = fixture.engine.columns(in: fixture.workspaceId)[0]
        column.width = .proportion(0.25)
        fixture.engine.toggleContainerFullPrimarySpan(column, context: fixture.context, state: &fixture.state)
        layout(&fixture)
        XCTAssertTrue(column.isFullWidth)
        XCTAssertEqual(column.savedWidth, .proportion(0.25))

        offer(.testing([2, 3]), to: fixture)
        XCTAssertTrue(fixture.engine.snapColumnsToProfileWidths(context: fixture.context, state: &fixture.state))

        XCTAssertTrue(column.isFullWidth, "still full width")
        XCTAssertEqual(column.savedWidth, .proportion(1.0 / 3.0))
        XCTAssertFalse(fixture.engine.snapColumnsToProfileWidths(context: fixture.context, state: &fixture.state))

        fixture.engine.toggleContainerFullPrimarySpan(column, context: fixture.context, state: &fixture.state)
        XCTAssertFalse(column.isFullWidth)
        XCTAssertEqual(column.width, .proportion(1.0 / 3.0), "turning full width off returns to a width on offer")
    }

    // MARK: History after a divisions change

    private func recordAWidthChange(_ fixture: inout Fixture) {
        let column = fixture.engine.columns(in: fixture.workspaceId)[0]
        let before = fixture.engine.layoutSnapshot(in: fixture.workspaceId, focused: nil)
        column.width = .proportion(2.0 / 3.0)
        fixture.engine.recordLayoutChange(in: fixture.workspaceId, since: before)
    }

    func testUndoForgetsStepsWhenTheScreensWidthsChange() {
        var fixture = makeFixture(columns: 2, profile: .testing([2, 3, 4]))
        recordAWidthChange(&fixture)
        let widthsBefore = fixture.engine.offeredWidthsByWorkspace()

        offer(.testing([2, 3]), to: fixture)

        XCTAssertTrue(fixture.engine.clearLayoutHistoryWhereWidthsChanged(from: widthsBefore))
        XCTAssertNil(fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil))
    }

    func testUndoKeepsItsStepsWhenOnlyTheOpeningWidthChanges() {
        var fixture = makeFixture(columns: 2, profile: .testing([2, 3, 4], opening: ScreenFraction(1, 4)))
        recordAWidthChange(&fixture)
        let widthsBefore = fixture.engine.offeredWidthsByWorkspace()

        offer(.testing([2, 3, 4], opening: ScreenFraction(1, 2)), to: fixture)

        XCTAssertFalse(fixture.engine.clearLayoutHistoryWhereWidthsChanged(from: widthsBefore))
        XCTAssertNotNil(fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil))
    }
}
