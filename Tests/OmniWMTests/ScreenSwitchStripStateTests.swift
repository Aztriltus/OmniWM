// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// What a switch between the laptop screen and an external screen does to tabs and to undo history.
@MainActor
final class ScreenSwitchStripStateTests: XCTestCase {
    private struct Screen {
        let monitor: Monitor
        let profile: ScreenProfile

        var identity: ScreenIdentity {
            ScreenIdentity(monitor: monitor)!
        }
    }

    private let workspaceId = WorkspaceDescriptor.ID()
    private let large = Screen(
        monitor: ScreenSwitchStripStateTests.makeMonitor(displayId: 11, width: 3_840, uuid: "33333333-3333-3333-3333-333333333333"),
        profile: ScreenProfile(kind: .large)
    )
    private let laptop = Screen(
        monitor: ScreenSwitchStripStateTests.makeMonitor(displayId: 12, width: 1_512, uuid: "44444444-4444-4444-4444-444444444444"),
        profile: ScreenProfile(kind: .laptop)
    )
    private lazy var engine = NiriLayoutEngine()
    private var memory = ScreenArrangementMemory()
    private var current: Screen?

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 8, windowId: id)
    }

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private func column(_ id: Int) -> NiriContainer {
        engine.findColumn(containing: window(id), in: workspaceId)!
    }

    private func order() -> [[WindowToken]] {
        engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) }
    }

    private func assign(to screen: Screen) {
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: screen.monitor)],
            orientations: [screen.monitor.id: .horizontal]
        )
    }

    private func setUp(on screen: Screen) {
        engine.isMutationSanctioned = true
        for target in [large, laptop] {
            _ = engine.ensureMonitor(for: target.monitor.id, monitor: target.monitor, orientation: .horizontal)
            var settings = engine.globalResolvedSettings()
            settings.screenProfile = target.profile
            engine.updateMonitorSettings(settings, for: target.monitor.id)
        }
        assign(to: screen)
        current = screen
    }

    @discardableResult
    private func switchScreen(to screen: Screen?) -> ScreenChange? {
        let departure = memory.depart(from: current?.identity, engine: engine, workspaceId: workspaceId, focused: nil)
        if let screen {
            assign(to: screen)
            current = screen
        }
        return memory.arrive(departure, on: screen?.identity, engine: engine)
    }

    /// Windows 1, 2 and 3 stacked in one tabbed column showing tab 2, and window 4 in a column of its own.
    private func buildTabbedStrip() {
        setUp(on: large)
        for id in 1 ... 4 {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil)
        }
        let tabs = column(1)
        for id in [2, 3] {
            let source = column(id)
            tabs.insertChild(window(id), at: tabs.windowNodes.count)
            if source.windowNodes.isEmpty { source.remove() }
        }
        tabs.displayMode = .tabbed
        tabs.setActiveTileIdx(1)
        engine.updateTabbedColumnVisibility(column: tabs)
    }

    /// One recorded, undoable change: column 4 gets a different width.
    private func recordAnUndoStep() {
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)
        column(4).width = .proportion(0.5)
        engine.recordLayoutChange(in: workspaceId, since: before)
    }

    private func canUndo() -> Bool {
        engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil) != nil
    }

    // MARK: Tabs across a screen switch

    func testATabbedColumnComesBackTabbedWithTheSameTabShowingAfterAWholeRoundTrip() {
        buildTabbedStrip()

        switchScreen(to: laptop)
        switchScreen(to: large)

        XCTAssertEqual(order(), [[token(1), token(2), token(3)], [token(4)]])
        XCTAssertEqual(column(1).displayMode, .tabbed)
        XCTAssertEqual(column(1).activeTileIdx, 1)
    }

    func testOnlyTheActiveTabIsShownAfterTheRoundTrip() {
        buildTabbedStrip()

        switchScreen(to: laptop)
        switchScreen(to: large)

        XCTAssertEqual([1, 2, 3, 4].map { window($0).isHiddenInTabbedMode }, [true, false, true, false])
    }

    func testTheTabbedColumnKeepsItsTabsOnTheLaptopToo() {
        buildTabbedStrip()

        switchScreen(to: laptop)

        XCTAssertEqual(column(2).displayMode, .tabbed)
        XCTAssertEqual(column(2).windowNodes.map(\.token), [token(1), token(2), token(3)])
        XCTAssertEqual([1, 2, 3].map { window($0).isHiddenInTabbedMode }, [true, false, true])
    }

    // MARK: Undo history across a screen switch

    func testUndoHistoryIsClearedWhenTheStripMovesToAScreenItHasNotUsedBefore() {
        buildTabbedStrip()
        recordAnUndoStep()

        switchScreen(to: laptop)

        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
    }

    func testUndoHistoryIsClearedWhenTheStripGoesBackToAScreenItKnows() {
        buildTabbedStrip()
        switchScreen(to: laptop)
        recordAnUndoStep()

        switchScreen(to: large)

        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
    }

    func testRedoHistoryIsClearedByAScreenSwitchToo() {
        buildTabbedStrip()
        recordAnUndoStep()
        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))

        switchScreen(to: laptop)

        XCTAssertNil(engine.stepLayoutHistory(.redo, in: workspaceId, focused: nil))
    }

    func testUndoHistoryIsKeptWhileTheSameScreenStaysInUse() {
        buildTabbedStrip()
        recordAnUndoStep()

        XCTAssertNil(switchScreen(to: large))

        XCTAssertTrue(canUndo())
    }

    func testUndoHistoryIsKeptWhenNoDisplayIsConnectedForAMoment() {
        buildTabbedStrip()
        recordAnUndoStep()

        XCTAssertNil(switchScreen(to: nil))

        XCTAssertTrue(canUndo())
    }

    func testChangesMadeAfterASwitchCanBeUndoneAgain() {
        buildTabbedStrip()
        recordAnUndoStep()
        switchScreen(to: laptop)

        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)
        column(4).width = .proportion(0.5)
        engine.recordLayoutChange(in: workspaceId, since: before)

        XCTAssertTrue(canUndo())
        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil), "only that one step")
    }

    private nonisolated static func makeMonitor(displayId: CGDirectDisplayID, width: CGFloat, uuid: String) -> Monitor {
        let frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        return Monitor(
            id: Monitor.ID(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(displayId)",
            displayUUID: uuid
        )
    }
}
