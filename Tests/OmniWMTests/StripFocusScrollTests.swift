// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Where the strip scrolls when focus moves: a click on a parked column's edge, an app activating one of its
/// windows, and focus landing on a floating window in the desktop tile.
@MainActor
final class StripFocusScrollTests: XCTestCase {
    /// Five columns each wide enough that its neighbours are parked off the screen's edges.
    private func wideStrip(columns: Int = 5) -> StripFixture {
        StripFixture(shares: Array(repeating: 0.8, count: columns))
    }

    private func isOnScreen(_ number: Int, in fixture: StripFixture) -> Bool {
        guard let frame = fixture.frames()[number] else { return false }
        return frame.minX >= fixture.frame.minX - 0.5 && frame.maxX <= fixture.frame.maxX + 0.5
    }

    private func visibleWindows(in fixture: StripFixture) -> [Int] {
        fixture.windows.indices.map { $0 + 1 }.filter { isOnScreen($0, in: fixture) }
    }

    // MARK: Clicking a parked column's edge

    func testClickingTheRightEdgeFocusesTheColumnParkedThere() throws {
        let fixture = wideStrip()
        fixture.focus(2)
        XCTAssertEqual(visibleWindows(in: fixture), [2])

        let target = try XCTUnwrap(fixture.engine.focusColumn(
            2, currentSelection: fixture.window(2), context: fixture.context, state: &fixture.state
        ))

        XCTAssertTrue(target === fixture.window(3))
        XCTAssertEqual(visibleWindows(in: fixture), [3])
    }

    func testClickingTheLeftEdgeFocusesTheColumnParkedThere() throws {
        let fixture = wideStrip()
        fixture.focus(3)

        let target = try XCTUnwrap(fixture.engine.focusColumn(
            1, currentSelection: fixture.window(3), context: fixture.context, state: &fixture.state
        ))

        XCTAssertTrue(target === fixture.window(2))
        XCTAssertEqual(visibleWindows(in: fixture), [2])
    }

    func testTheFocusedColumnBecomesTheActiveOne() {
        let fixture = wideStrip()
        fixture.focus(2)

        _ = fixture.engine.focusColumn(
            2, currentSelection: fixture.window(2), context: fixture.context, state: &fixture.state
        )

        XCTAssertEqual(fixture.state.activeColumnIndex, 2)
    }

    func testThereIsNoColumnToFocusBeyondEitherEndOfTheStrip() {
        let fixture = wideStrip()
        fixture.focus(1)

        XCTAssertNil(fixture.engine.focusColumn(
            -1, currentSelection: fixture.window(1), context: fixture.context, state: &fixture.state
        ))
        fixture.focus(5)
        XCTAssertNil(fixture.engine.focusColumn(
            5, currentSelection: fixture.window(5), context: fixture.context, state: &fixture.state
        ))
    }

    func testClickingAnEdgeOfATabbedColumnFocusesItsShownTab() throws {
        let fixture = wideStrip(columns: 3)
        let tabs = fixture.column(of: 3)
        let source = fixture.column(of: 2)
        // Stack 2 onto 3, then show the second tab of the stack: window 2.
        tabs.insertChild(fixture.window(2), at: tabs.windowNodes.count)
        if source.windowNodes.isEmpty { source.remove() }
        tabs.displayMode = .tabbed
        tabs.setActiveTileIdx(1)
        fixture.engine.updateTabbedColumnVisibility(column: tabs)
        fixture.focus(1)

        let target = try XCTUnwrap(fixture.engine.focusColumn(
            1, currentSelection: fixture.window(1), context: fixture.context, state: &fixture.state
        ))

        XCTAssertTrue(target === fixture.window(2))
    }

    // MARK: An app activating one of its windows

    func testActivatingAWindowFarOffScreenScrollsItIntoView() {
        let fixture = wideStrip()
        fixture.focus(1)
        XCTAssertFalse(isOnScreen(5, in: fixture))

        fixture.focus(5)

        XCTAssertTrue(isOnScreen(5, in: fixture))
    }

    func testActivatingAWindowThatIsAlreadyShownDoesNotMoveTheStrip() {
        let fixture = StripFixture(shares: [1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1.0 / 3])
        fixture.focus(1)
        let before = fixture.frames()
        XCTAssertTrue(isOnScreen(2, in: fixture))

        fixture.focus(2)

        XCTAssertEqual(fixture.frames(), before, "every window stays exactly where it was drawn")
        XCTAssertEqual(fixture.state.activeColumnIndex, 1)
    }

    func testActivatingAPartlyShownWindowScrollsJustEnoughToShowItWhole() {
        let fixture = StripFixture(shares: Array(repeating: 0.4, count: 5))
        fixture.focus(1)
        let before = fixture.frames()
        XCTAssertEqual(visibleWindows(in: fixture), [1, 2])

        fixture.focus(3)

        XCTAssertTrue(isOnScreen(3, in: fixture))
        XCTAssertEqual(
            fixture.frames()[3]?.maxX ?? 0, fixture.frame.maxX - FixedSettings.innerGap, accuracy: 1,
            "the new window sits against the right edge"
        )
        XCTAssertNotEqual(fixture.frames()[3], before[3])
    }

    func testActivatingTheLastWindowShowsItAgainstTheRightEdge() {
        let fixture = wideStrip()

        fixture.focus(5)

        XCTAssertEqual(visibleWindows(in: fixture), [5])
        XCTAssertEqual(
            fixture.frames()[5]?.maxX ?? 0, fixture.frame.maxX - FixedSettings.innerGap, accuracy: 1
        )
    }

    // MARK: A floating window in the desktop tile

    private func floatWindow(_ id: Int, in fixture: StripFixture, after focused: Int) {
        fixture.engine.addDesktopTileWindow(
            token: WindowToken(pid: 620, windowId: id),
            arrivalSize: CGSize(width: 400, height: 300),
            to: fixture.workspaceId,
            focusedToken: fixture.window(focused).token
        )
    }

    func testFocusingAFloatingWindowScrollsTheStripToTheDesktopTile() throws {
        let fixture = wideStrip()
        fixture.focus(5)
        floatWindow(10, in: fixture, after: 5)
        let tile = try XCTUnwrap(fixture.engine.desktopTile(in: fixture.workspaceId))
        let floating = try XCTUnwrap(tile.windowNodes.first)
        fixture.focus(1)
        XCTAssertFalse(tileIsOnScreen(tile, in: fixture))

        fixture.engine.ensureSelectionVisible(node: floating, context: fixture.context, state: &fixture.state)

        XCTAssertTrue(tileIsOnScreen(tile, in: fixture))
    }

    func testFocusingATiledWindowAfterAFloatingOneScrollsBackToTheTiledColumn() throws {
        let fixture = wideStrip()
        fixture.focus(5)
        floatWindow(10, in: fixture, after: 5)
        let tile = try XCTUnwrap(fixture.engine.desktopTile(in: fixture.workspaceId))
        let floating = try XCTUnwrap(tile.windowNodes.first)
        fixture.engine.ensureSelectionVisible(node: floating, context: fixture.context, state: &fixture.state)

        fixture.focus(1)

        XCTAssertTrue(isOnScreen(1, in: fixture))
        XCTAssertFalse(tileIsOnScreen(tile, in: fixture))
    }

    private func tileIsOnScreen(_ tile: NiriContainer, in fixture: StripFixture) -> Bool {
        guard let floating = tile.windowNodes.first,
              let frame = fixture.engine.calculateLayout(
                  state: fixture.state,
                  workspaceId: fixture.workspaceId,
                  monitorFrame: fixture.frame,
                  gaps: (horizontal: FixedSettings.innerGap, vertical: FixedSettings.innerGap),
                  scale: 2,
                  orientation: .horizontal
              )[floating.token]
        else { return false }
        return frame.minX >= fixture.frame.minX - 0.5 && frame.maxX <= fixture.frame.maxX + 0.5
    }

    // MARK: Focus origins

    func testOnlyPointerHoverAndFocusFollowsMouseKeepTheStripWhereItIs() {
        XCTAssertFalse(ManagedFocusOrigin.keyboardOrProgrammatic.preservesViewportOnActivation)
        XCTAssertFalse(ManagedFocusOrigin.pointerSelection.preservesViewportOnActivation)
        XCTAssertTrue(ManagedFocusOrigin.pointerHover.preservesViewportOnActivation)
        XCTAssertTrue(ManagedFocusOrigin.focusFollowsMouse.preservesViewportOnActivation)
    }

    func testTheStrongerFocusOriginWinsWhenTwoRequestsMerge() {
        XCTAssertEqual(ManagedFocusOrigin.pointerHover.merged(with: .keyboardOrProgrammatic), .keyboardOrProgrammatic)
        XCTAssertEqual(ManagedFocusOrigin.keyboardOrProgrammatic.merged(with: .pointerHover), .keyboardOrProgrammatic)
        XCTAssertEqual(ManagedFocusOrigin.focusFollowsMouse.merged(with: .pointerSelection), .pointerSelection)
        XCTAssertEqual(ManagedFocusOrigin.pointerSelection.merged(with: .pointerHover), .pointerSelection)
        XCTAssertEqual(ManagedFocusOrigin.pointerHover.merged(with: .pointerHover), .pointerHover)
    }
}
