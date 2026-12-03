// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Columns that show their windows as tabs: switching tabs on and off, which tab is showing, and what happens
/// to the tabs when a window leaves.
@MainActor
final class TabbedColumnTests: XCTestCase {
    /// Four windows in four columns of a half, then 2 and 3 stacked onto 1: columns are [1, 2, 3] and [4].
    private func stackedStrip() -> StripFixture {
        let fixture = StripFixture(shares: [0.5, 0.5, 0.5, 0.5])
        let target = fixture.column(of: 1)
        for number in [2, 3] {
            let source = fixture.column(of: number)
            target.insertChild(fixture.window(number), at: target.windowNodes.count)
            if source.windowNodes.isEmpty { source.remove() }
        }
        XCTAssertEqual(fixture.arrangement, [[1, 2, 3], [4]])
        return fixture
    }

    private func toggleTabs(_ number: Int, in fixture: StripFixture) {
        fixture.engine.toggleColumnTabbed(
            fixture.column(of: number), in: fixture.workspaceId, motion: .disabled, orientation: .horizontal
        )
    }

    private func select(tab number: Int, in fixture: StripFixture) {
        fixture.engine.activateWindow(fixture.window(number).id, in: fixture.workspaceId)
    }

    private func shown(_ fixture: StripFixture) -> [Int] {
        (1 ... 4).filter { !fixture.window($0).isHiddenInTabbedMode }
    }

    // MARK: Switching tabs on and off

    func testTabsOnShowsOnlyTheActiveWindowOfTheColumn() {
        let fixture = stackedStrip()
        select(tab: 2, in: fixture)

        toggleTabs(1, in: fixture)

        XCTAssertEqual(fixture.column(of: 1).displayMode, .tabbed)
        XCTAssertEqual(shown(fixture), [2, 4])
    }

    func testTabsOffShowsEveryWindowAgain() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)

        toggleTabs(1, in: fixture)

        XCTAssertEqual(fixture.column(of: 1).displayMode, .normal)
        XCTAssertEqual(shown(fixture), [1, 2, 3, 4])
    }

    func testTabsOnOneColumnLeaveTheOtherColumnsAlone() {
        let fixture = stackedStrip()

        toggleTabs(1, in: fixture)

        XCTAssertEqual(fixture.column(of: 4).displayMode, .normal)
        XCTAssertFalse(fixture.window(4).isHiddenInTabbedMode)
    }

    func testTurningTabsOnAndOffKeepsTheOrderAndTheWidthOfTheColumn() {
        let fixture = stackedStrip()
        let width = fixture.column(of: 1).width

        toggleTabs(1, in: fixture)
        toggleTabs(1, in: fixture)

        XCTAssertEqual(fixture.arrangement, [[1, 2, 3], [4]])
        XCTAssertEqual(fixture.column(of: 1).width, width)
    }

    func testTabsAreOneUndoStepAndUndoShowsEveryWindowAgain() {
        let fixture = stackedStrip()
        let before = fixture.snapshot()

        toggleTabs(1, in: fixture)
        fixture.engine.recordLayoutChange(in: fixture.workspaceId, since: before)
        XCTAssertNotNil(fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil))

        XCTAssertEqual(fixture.column(of: 1).displayMode, .normal)
        XCTAssertEqual(shown(fixture), [1, 2, 3, 4])
    }

    // MARK: Which tab is showing

    func testSelectingATabShowsItAndHidesTheOthers() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)

        select(tab: 3, in: fixture)

        XCTAssertEqual(fixture.column(of: 1).activeTileIdx, 2)
        XCTAssertEqual(shown(fixture), [3, 4])
    }

    func testSelectingATabInANormalColumnHidesNothing() {
        let fixture = stackedStrip()

        select(tab: 2, in: fixture)

        XCTAssertEqual(shown(fixture), [1, 2, 3, 4])
    }

    func testTheActiveTabIsStillTheSameWindowAfterTabsAreTurnedOnAndOff() {
        let fixture = stackedStrip()
        select(tab: 3, in: fixture)

        toggleTabs(1, in: fixture)
        toggleTabs(1, in: fixture)

        XCTAssertEqual(fixture.column(of: 1).activeTileIdx, 2)
    }

    func testClosingTheActiveLastTabShowsThePreviousTab() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)
        select(tab: 3, in: fixture)

        fixture.engine.removeWindow(token: fixture.window(3).token, in: fixture.workspaceId)

        let column = fixture.column(of: 1)
        XCTAssertEqual(column.windowNodes.count, 2)
        XCTAssertEqual(column.activeTileIdx, 1)
        XCTAssertEqual(column.activeWindow === fixture.window(2), true)
    }

    // MARK: Moving a window out of a tabbed column

    func testMovingTheActiveTabSidewaysGivesItAColumnOfItsOwnOnThatSide() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)
        select(tab: 2, in: fixture)
        fixture.state.selectedNodeId = fixture.window(2).id

        let move = fixture.engine.shortcutMoveSideways(
            fixture.window(2), direction: .right, context: fixture.context, state: &fixture.state
        )

        XCTAssertEqual(move, .windowExpelled)
        XCTAssertEqual(fixture.arrangement, [[1, 3], [2], [4]])
    }

    func testTheWindowThatLeftATabbedColumnIsShownAndTheColumnStaysTabbed() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)
        select(tab: 2, in: fixture)
        fixture.state.selectedNodeId = fixture.window(2).id

        _ = fixture.engine.shortcutMoveSideways(
            fixture.window(2), direction: .left, context: fixture.context, state: &fixture.state
        )
        fixture.engine.updateTabbedColumnVisibility(column: fixture.column(of: 1))

        XCTAssertEqual(fixture.arrangement, [[2], [1, 3], [4]])
        XCTAssertEqual(fixture.column(of: 1).displayMode, .tabbed)
        XCTAssertFalse(fixture.window(2).isHiddenInTabbedMode)
        XCTAssertEqual(fixture.column(of: 1).windowNodes.filter { !$0.isHiddenInTabbedMode }.count, 1)
    }

    func testMovingATabUpOrDownReordersTheTabsInsideTheColumn() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)
        fixture.state.selectedNodeId = fixture.window(1).id

        let move = fixture.engine.shortcutMoveVertically(
            fixture.window(1), direction: .up, context: fixture.context, state: &fixture.state
        )

        XCTAssertEqual(move, .windowMovedInColumn)
        XCTAssertEqual(fixture.arrangement, [[2, 1, 3], [4]])
        XCTAssertEqual(fixture.column(of: 1).displayMode, .tabbed)
    }

    func testTheOnlyTabLeftInAColumnIsNotHidden() {
        let fixture = stackedStrip()
        toggleTabs(1, in: fixture)
        fixture.engine.removeWindow(token: fixture.window(3).token, in: fixture.workspaceId)
        fixture.engine.removeWindow(token: fixture.window(2).token, in: fixture.workspaceId)

        fixture.engine.updateTabbedColumnVisibility(column: fixture.column(of: 1))

        XCTAssertEqual(fixture.column(of: 1).windowNodes.count, 1)
        XCTAssertFalse(fixture.window(1).isHiddenInTabbedMode)
    }
}
