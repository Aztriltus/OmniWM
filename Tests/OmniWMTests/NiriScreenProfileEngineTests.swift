// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The engine reads widths, opening width and rows from the profile of the screen a strip is on.
@MainActor
final class NiriScreenProfileEngineTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 1200, height: 900)
    private let gap: CGFloat = 0

    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let monitor: Monitor
        let orientation: Monitor.Orientation
        var windows: [NiriWindow]
        var state: ViewportState

        var context: NiriInteractionContext {
            NiriInteractionContext(
                workspaceId: workspaceId,
                motion: .disabled,
                workingFrame: CGRect(x: 0, y: 0, width: 1200, height: 900),
                gaps: 0,
                orientation: orientation
            )
        }

        func column(_ index: Int) -> NiriContainer {
            engine.columns(in: workspaceId)[index]
        }
    }

    /// The strip's screen gets `profile`; the engine-wide fallback is deliberately different.
    private func makeFixture(
        profile: ScreenProfile,
        windows count: Int = 1,
        orientation: Monitor.Orientation = .horizontal
    ) -> Fixture {
        let engine = NiriLayoutEngine()
        engine.screenProfile = .testing([4], opening: ScreenFraction(1, 4))
        let workspaceId = WorkspaceDescriptor.ID()
        let monitor = Monitor(
            id: Monitor.ID(displayId: 61), displayId: 61,
            frame: frame, visibleFrame: frame, hasNotch: false, name: "Profile display"
        )
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: monitor)], orientations: [monitor.id: orientation]
        )
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = profile
        engine.updateMonitorSettings(settings, for: monitor.id)
        var windows: [NiriWindow] = []
        for index in 0 ..< count {
            windows.append(engine.addWindow(
                token: WindowToken(pid: 610, windowId: index + 1),
                to: workspaceId,
                afterSelection: windows.last?.id
            ))
        }
        let state = ViewportState(selectedNodeId: windows.first?.id)
        return Fixture(
            engine: engine, workspaceId: workspaceId, monitor: monitor, orientation: orientation,
            windows: windows, state: state
        )
    }

    private func layout(_ fixture: Fixture) -> [WindowToken: CGRect] {
        fixture.engine.calculateLayout(
            state: fixture.state, workspaceId: fixture.workspaceId, monitorFrame: frame,
            gaps: (gap, gap), orientation: fixture.orientation
        )
    }

    private func share(_ spec: ProportionalSize) -> CGFloat? {
        if case let .proportion(value) = spec { return value }
        return nil
    }

    // MARK: Cycling

    func testCyclingOnHalvesAndThirdsVisitsExactlyThoseWidths() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 3)), windows: 2)
        let column = fixture.column(0)
        _ = layout(fixture)
        XCTAssertEqual(column.width, .proportion(1.0 / 3.0))

        var visited: [CGFloat] = []
        for _ in 0 ..< 4 {
            fixture.engine.toggleContainerPrimarySpan(
                column, forwards: true, context: fixture.context, state: &fixture.state
            )
            visited.append(try XCTUnwrap(share(column.width)))
        }

        XCTAssertEqual(visited, [0.5, 2.0 / 3.0, 1, 1.0 / 3.0])
        XCTAssertEqual(column.presetWidthIdx, 0)
    }

    func testCyclingBackwardsVisitsTheSameWidthsInReverse() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2)
        let column = fixture.column(0)
        _ = layout(fixture)

        var visited: [CGFloat] = []
        for _ in 0 ..< 4 {
            fixture.engine.toggleContainerPrimarySpan(
                column, forwards: false, context: fixture.context, state: &fixture.state
            )
            visited.append(try XCTUnwrap(share(column.width)))
        }

        XCTAssertEqual(visited, [1.0 / 3.0, 1, 2.0 / 3.0, 0.5])
    }

    func testCyclingAWidthOffTheListMovesToTheNextWidthOnTheList() throws {
        var fixture = makeFixture(profile: .testing([2, 3]), windows: 2)
        let column = fixture.column(0)
        column.width = .proportion(0.4)
        column.presetWidthIdx = nil
        column.cachedWidth = 0
        _ = layout(fixture)

        fixture.engine.toggleContainerPrimarySpan(column, forwards: true, context: fixture.context, state: &fixture.state)

        XCTAssertEqual(column.width, .proportion(0.5))
    }

    func testKeyboardStepsStopAtEitherEndOfTheScreensWidths() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(2, 3)), windows: 2)
        let column = fixture.column(0)
        _ = layout(fixture)

        XCTAssertTrue(fixture.engine.stepContainerPrimarySpan(
            column, wider: true, context: fixture.context, state: &fixture.state
        ))
        XCTAssertEqual(column.width, .proportion(1))
        XCTAssertFalse(fixture.engine.stepContainerPrimarySpan(
            column, wider: true, context: fixture.context, state: &fixture.state
        ))
        XCTAssertEqual(column.width, .proportion(1))

        var narrower: [CGFloat] = []
        while fixture.engine.stepContainerPrimarySpan(
            column, wider: false, context: fixture.context, state: &fixture.state
        ) {
            narrower.append(try XCTUnwrap(share(column.width)))
        }
        XCTAssertEqual(narrower, [2.0 / 3.0, 0.5, 1.0 / 3.0])
    }

    // MARK: Opening width

    func testANewColumnOpensAtTheOpeningWidthOfItsScreen() {
        let fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(2, 3)), windows: 2)

        for index in 0 ..< 2 {
            XCTAssertEqual(fixture.column(index).width, .proportion(2.0 / 3.0))
            XCTAssertEqual(fixture.column(index).presetWidthIdx, 2)
        }
    }

    // MARK: Drag resize

    func testADragFollowsThePointerAsAShareAndSettlesOnTheNearestWidth() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2)
        let column = fixture.column(0)
        let shown = try XCTUnwrap(layout(fixture)[fixture.windows[0].token])
        XCTAssertEqual(shown.width, 600)
        let start = CGPoint(x: shown.maxX, y: shown.midY)
        XCTAssertTrue(fixture.engine.interactiveResizeBegin(
            windowId: fixture.windows[0].id, edges: .right, startLocation: start,
            in: fixture.workspaceId, orientation: .horizontal, viewOffset: fixture.state.viewOffset
        ))

        XCTAssertTrue(fixture.engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: start.x + 150, y: start.y), monitorFrame: frame,
            gaps: .init(horizontal: gap, vertical: gap), viewportState: { mutate in mutate(&fixture.state) }
        ))
        XCTAssertEqual(column.cachedWidth, 750, "the column follows the pointer while dragging")
        XCTAssertEqual(try XCTUnwrap(share(column.width)), 750.0 / 1200.0, accuracy: 1e-9, "stored as a share")

        fixture.engine.interactiveResizeEnd(motion: .disabled, state: &fixture.state, workingFrame: frame, gaps: gap)

        XCTAssertEqual(column.width, .proportion(2.0 / 3.0), "750 of 1200 is nearest 2/3")
        XCTAssertEqual(column.presetWidthIdx, 2)
        XCTAssertEqual(column.cachedWidth, 800)
        XCTAssertNil(fixture.engine.interactiveResize)
    }

    func testADragSettlesOnTheNextWidthUpWhenTheNearestIsBelowTheWindowsMinimum() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2)
        let column = fixture.column(0)
        fixture.engine.updateWindowConstraints(
            for: fixture.windows[0].token,
            constraints: WindowSizeConstraints(minSize: CGSize(width: 450, height: 1), maxSize: .zero, isFixed: false),
            in: fixture.workspaceId,
            motion: .disabled
        )
        let shown = try XCTUnwrap(layout(fixture)[fixture.windows[0].token])
        let start = CGPoint(x: shown.maxX, y: shown.midY)
        XCTAssertTrue(fixture.engine.interactiveResizeBegin(
            windowId: fixture.windows[0].id, edges: .right, startLocation: start,
            in: fixture.workspaceId, orientation: .horizontal, viewOffset: fixture.state.viewOffset
        ))
        _ = fixture.engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: start.x - 300, y: start.y), monitorFrame: frame,
            gaps: .init(horizontal: gap, vertical: gap), viewportState: { mutate in mutate(&fixture.state) }
        )
        XCTAssertEqual(column.cachedWidth, 450, "the drag stops at the window's minimum")

        fixture.engine.interactiveResizeEnd(motion: .disabled, state: &fixture.state, workingFrame: frame, gaps: gap)

        XCTAssertEqual(column.width, .proportion(0.5), "1/3 is nearest but narrower than 450 points")
    }

    func testALeadingEdgeDragKeepsTheTrailingEdgeStillWhenItSettles() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2)
        let column = fixture.column(1)
        fixture.state.selectedNodeId = fixture.windows[1].id
        let shown = try XCTUnwrap(layout(fixture)[fixture.windows[1].token])
        XCTAssertEqual(shown.maxX, 1200)
        let start = CGPoint(x: shown.minX, y: shown.midY)
        XCTAssertTrue(fixture.engine.interactiveResizeBegin(
            windowId: fixture.windows[1].id, edges: .left, startLocation: start,
            in: fixture.workspaceId, orientation: .horizontal, viewOffset: fixture.state.viewOffset
        ))
        _ = fixture.engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: start.x + 160, y: start.y), monitorFrame: frame,
            gaps: .init(horizontal: gap, vertical: gap), viewportState: { mutate in mutate(&fixture.state) }
        )
        XCTAssertEqual(try XCTUnwrap(layout(fixture)[fixture.windows[1].token]).maxX, 1200, accuracy: 0.5)

        fixture.engine.interactiveResizeEnd(motion: .disabled, state: &fixture.state, workingFrame: frame, gaps: gap)

        XCTAssertEqual(column.width, .proportion(1.0 / 3.0), "440 of 1200 is nearest 1/3")
        let settled = try XCTUnwrap(layout(fixture)[fixture.windows[1].token])
        XCTAssertEqual(settled.width, 400, accuracy: 0.5)
        XCTAssertEqual(settled.maxX, 1200, accuracy: 0.5)
    }

    func testADragNeverSettlesPastTheWindowsMaximum() throws {
        var fixture = makeFixture(profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2)
        let column = fixture.column(0)
        fixture.engine.updateWindowConstraints(
            for: fixture.windows[0].token,
            constraints: WindowSizeConstraints(
                minSize: CGSize(width: 1, height: 1), maxSize: CGSize(width: 700, height: 0), isFixed: false
            ),
            in: fixture.workspaceId,
            motion: .disabled
        )
        let shown = try XCTUnwrap(layout(fixture)[fixture.windows[0].token])
        let start = CGPoint(x: shown.maxX, y: shown.midY)
        XCTAssertTrue(fixture.engine.interactiveResizeBegin(
            windowId: fixture.windows[0].id, edges: .right, startLocation: start,
            in: fixture.workspaceId, orientation: .horizontal, viewOffset: fixture.state.viewOffset
        ))
        _ = fixture.engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: start.x + 300, y: start.y), monitorFrame: frame,
            gaps: .init(horizontal: gap, vertical: gap), viewportState: { mutate in mutate(&fixture.state) }
        )
        XCTAssertEqual(column.cachedWidth, 700)

        fixture.engine.interactiveResizeEnd(motion: .disabled, state: &fixture.state, workingFrame: frame, gaps: gap)

        XCTAssertEqual(column.width, .proportion(0.5), "700 of 1200 ties 1/2 and 2/3; 2/3 is past the maximum")
        XCTAssertEqual(column.cachedWidth, 600)
    }

    func testAVerticalStripDragSettlesTheHeightOnTheNearestWidth() throws {
        var fixture = makeFixture(
            profile: .testing([2, 3], opening: ScreenFraction(1, 2)), windows: 2, orientation: .vertical
        )
        let column = fixture.column(0)
        let shown = try XCTUnwrap(layout(fixture)[fixture.windows[0].token])
        XCTAssertEqual(shown.height, 450)
        let start = CGPoint(x: shown.midX, y: shown.maxY)
        XCTAssertTrue(fixture.engine.interactiveResizeBegin(
            windowId: fixture.windows[0].id, edges: .top, startLocation: start,
            in: fixture.workspaceId, orientation: .vertical, viewOffset: fixture.state.viewOffset
        ))
        _ = fixture.engine.interactiveResizeUpdate(
            currentLocation: CGPoint(x: start.x, y: start.y - 120), monitorFrame: frame,
            gaps: .init(horizontal: gap, vertical: gap), viewportState: { mutate in mutate(&fixture.state) }
        )
        XCTAssertEqual(try XCTUnwrap(share(column.height)), 330.0 / 900.0, accuracy: 1e-9)

        fixture.engine.interactiveResizeEnd(motion: .disabled, state: &fixture.state, workingFrame: frame, gaps: gap)

        XCTAssertEqual(column.height, .proportion(1.0 / 3.0))
        XCTAssertEqual(column.cachedHeight, 300)
    }

    func testPixelWidthsThatReachALayoutAreStoredAsShares() {
        let fixture = makeFixture(profile: .testing([2, 3]), windows: 2)
        fixture.column(0).width = .fixed(300)
        fixture.column(1).savedWidth = .fixed(900)

        _ = layout(fixture)

        XCTAssertEqual(fixture.column(0).width, .proportion(0.25))
        XCTAssertEqual(fixture.column(1).savedWidth, .proportion(0.75))
    }

    // MARK: Automatic rows

    private func open(_ fixture: inout Fixture, windowId: Int) -> NiriWindow {
        let token = WindowToken(pid: 610, windowId: windowId)
        fixture.engine.noteOpeningWindow(token)
        let window = fixture.engine.addWindow(
            token: token,
            to: fixture.workspaceId,
            afterSelection: fixture.state.selectedNodeId,
            focusedToken: fixture.windows.last?.token
        )
        fixture.windows.append(window)
        return window
    }

    func testAutomaticRowsFillTheFocusedColumnToTwoThenOpenANewColumn() {
        let large = ScreenProfile(kind: .large)
        XCTAssertEqual(large.rows, 2)
        var fixture = makeFixture(profile: large)
        let first = fixture.windows[0]

        let second = open(&fixture, windowId: 2)
        XCTAssertEqual(fixture.engine.columns(in: fixture.workspaceId).count, 1)
        // Index 0 is the visual bottom of a column, so under the focused window is before it.
        XCTAssertEqual(fixture.column(0).windowNodes.map(\.id), [second.id, first.id], "under the focused window")

        let third = open(&fixture, windowId: 3)
        XCTAssertEqual(fixture.engine.columns(in: fixture.workspaceId).count, 2)
        guard fixture.engine.columns(in: fixture.workspaceId).count == 2 else { return }
        XCTAssertEqual(fixture.column(1).windowNodes.map(\.id), [third.id])
        XCTAssertEqual(fixture.column(1).width, .proportion(1.0 / 3.0))

        let fourth = open(&fixture, windowId: 4)
        XCTAssertEqual(fixture.column(1).windowNodes.map(\.id), [fourth.id, third.id], "under the focused window")
    }

    func testOneRowScreensNeverStackANewWindow() {
        for kind in [ScreenKind.laptop, .external] {
            var fixture = makeFixture(profile: ScreenProfile(kind: kind))
            _ = open(&fixture, windowId: 2)
            _ = open(&fixture, windowId: 3)

            XCTAssertEqual(fixture.engine.columns(in: fixture.workspaceId).map(\.windowNodes.count), [1, 1, 1], "\(kind)")
        }
    }

    func testAutomaticRowsFollowTheStoredRowsForEveryKind() {
        for kind in ScreenKind.allCases {
            var twoRows = makeFixture(profile: ScreenProfile(kind: kind, rows: 2))
            _ = open(&twoRows, windowId: 2)
            _ = open(&twoRows, windowId: 3)
            XCTAssertEqual(
                twoRows.engine.columns(in: twoRows.workspaceId).map(\.windowNodes.count), [2, 1], "\(kind) set to 2"
            )

            var oneRow = makeFixture(profile: ScreenProfile(kind: kind, rows: 1))
            _ = open(&oneRow, windowId: 2)
            _ = open(&oneRow, windowId: 3)
            XCTAssertEqual(
                oneRow.engine.columns(in: oneRow.workspaceId).map(\.windowNodes.count), [1, 1, 1], "\(kind) set to 1"
            )
        }
    }

    func testATabbedFocusedColumnIsNotFilled() {
        var fixture = makeFixture(profile: ScreenProfile(kind: .large))
        fixture.column(0).displayMode = .tabbed

        _ = open(&fixture, windowId: 2)

        XCTAssertEqual(fixture.engine.columns(in: fixture.workspaceId).map(\.windowNodes.count), [1, 1])
    }

    func testWindowsFoundAlreadyOpenOrPlacedExplicitlyAreNotStacked() {
        let fixture = makeFixture(profile: ScreenProfile(kind: .large))

        _ = fixture.engine.addWindow(
            token: WindowToken(pid: 610, windowId: 2), to: fixture.workspaceId,
            afterSelection: nil, focusedToken: fixture.windows[0].token
        )
        let ruled = WindowToken(pid: 610, windowId: 3)
        fixture.engine.noteOpeningWindow(ruled)
        _ = fixture.engine.addWindow(
            token: ruled, to: fixture.workspaceId, afterSelection: nil, focusedToken: fixture.windows[0].token,
            containerSizingState: fixture.engine.initialContainerSizingState(for: 0.5)
        )

        XCTAssertEqual(fixture.engine.columns(in: fixture.workspaceId).map(\.windowNodes.count), [1, 1, 1])
    }
}
