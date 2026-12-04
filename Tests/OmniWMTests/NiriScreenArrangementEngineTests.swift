// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class NiriScreenArrangementEngineTests: XCTestCase {
    private struct Screen {
        let monitor: Monitor
        let profile: ScreenProfile

        var identity: ScreenIdentity {
            ScreenIdentity(monitor: monitor)!
        }
    }

    private let workspaceId = WorkspaceDescriptor.ID()
    private let large = Screen(
        monitor: monitor(displayId: 1, width: 3_840, uuid: "11111111-1111-1111-1111-111111111111"),
        profile: ScreenProfile(kind: .large)
    )
    private let laptop = Screen(
        monitor: monitor(displayId: 2, width: 1_512, uuid: "22222222-2222-2222-2222-222222222222"),
        profile: ScreenProfile(kind: .laptop)
    )
    private lazy var engine = NiriLayoutEngine()
    private var memory = ScreenArrangementMemory()
    private var current: Screen?

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 7, windowId: id)
    }

    private func tokens(_ columns: [[Int]]) -> [[WindowToken]] {
        columns.map { $0.map(token) }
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

    private func widths() -> [ProportionalSize] {
        engine.columns(in: workspaceId).map(\.width)
    }

    private func stack(_ id: Int, onto target: Int) {
        let source = column(id)
        let destination = column(target)
        destination.insertChild(window(id), at: destination.windowNodes.count)
        if source.windowNodes.isEmpty { source.remove() }
    }

    private func tab(_ id: Int, active: Int) {
        let tabbed = column(id)
        tabbed.displayMode = .tabbed
        tabbed.setActiveTileIdx(active)
        engine.updateTabbedColumnVisibility(column: tabbed)
    }

    private func open(_ ids: ClosedRange<Int>) {
        for id in ids {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil)
        }
    }

    private func close(_ id: Int) {
        engine.removeWindow(token: token(id), in: workspaceId)
    }

    private func setUpEngine(on screen: Screen) {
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

    private func assign(to screen: Screen) {
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: screen.monitor)],
            orientations: [screen.monitor.id: .horizontal]
        )
    }

    @discardableResult
    private func switchScreen(to screen: Screen?, focused: Int? = nil) -> ScreenChange? {
        let departure = memory.depart(
            from: current?.identity,
            engine: engine,
            workspaceId: workspaceId,
            focused: focused.map(token)
        )
        if let screen {
            assign(to: screen)
            current = screen
        }
        return memory.arrive(departure, on: screen?.identity, engine: engine)
    }

    /// On the large screen: [1 over 2] at 1/3, [3] at 1/2, [4, 5 tabbed, 5 shown] at 1/3, [6] at 2/3.
    private func buildLargeStrip() {
        setUpEngine(on: large)
        open(1 ... 6)
        stack(2, onto: 1)
        stack(5, onto: 4)
        tab(4, active: 1)
        column(3).width = .proportion(0.5)
        column(6).width = .proportion(2.0 / 3.0)
        window(1).height = .auto(weight: 2)
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
    }

    func testFirstUseOfALaptopKeepsOrderOpensEveryColumnAtItsWidthAndSplitsStacks() {
        buildLargeStrip()

        let change = switchScreen(to: laptop)

        XCTAssertEqual(
            change,
            .switchScreens(outgoing: large.identity, incoming: laptop.identity, arrival: .derive)
        )
        // 2 was stacked above 1 (index 0 is the bottom), so it becomes the column on the left.
        XCTAssertEqual(order(), tokens([[2], [1], [3], [4, 5], [6]]))
        XCTAssertEqual(widths(), Array(repeating: .proportion(1), count: 5))
        XCTAssertEqual(column(4).displayMode, .tabbed)
        XCTAssertEqual(column(4).activeTileIdx, 1)
        XCTAssertEqual(window(1).height, .default)
    }

    func testFirstUseOfATwoRowScreenKeepsStacks() {
        setUpEngine(on: laptop)
        open(1 ... 3)
        stack(2, onto: 1)

        switchScreen(to: large)

        XCTAssertEqual(order(), tokens([[1, 2], [3]]))
        XCTAssertEqual(widths(), Array(repeating: .proportion(1.0 / 3.0), count: 2))
    }

    func testEachScreenGetsBackItsArrangementWithWindowsOpenedAndClosedMeanwhile() {
        buildLargeStrip()
        open(7 ... 7)
        stack(7, onto: 1)
        XCTAssertEqual(order(), tokens([[1, 2, 7], [3], [4, 5], [6]]))
        let largeWidths = widths()

        switchScreen(to: laptop)
        XCTAssertEqual(order(), tokens([[7], [2], [1], [3], [4, 5], [6]]))
        // Rearrange the laptop, then open 8 and close 2.
        engine.root(for: workspaceId)!.insertChild(column(6), at: 0)
        column(3).width = .proportion(0.5)
        open(8 ... 8)
        close(2)
        let laptopOrder = order()
        let laptopWidths = widths()
        XCTAssertEqual(laptopOrder, tokens([[6], [7], [1], [3], [4, 5], [8]]))

        let change = switchScreen(to: large, focused: 8)

        XCTAssertEqual(
            change,
            .switchScreens(outgoing: laptop.identity, incoming: large.identity, arrival: .restore)
        )
        // 2 is gone, 8 sits after the column of 5, the window before it on the laptop.
        XCTAssertEqual(order(), tokens([[1, 7], [3], [4, 5], [8], [6]]))
        XCTAssertEqual(
            widths(),
            [largeWidths[0], largeWidths[1], largeWidths[2], .proportion(1.0 / 3.0), largeWidths[3]]
        )
        XCTAssertEqual(column(4).displayMode, .tabbed)
        XCTAssertEqual(column(4).activeTileIdx, 1)
        XCTAssertEqual(window(1).height, .auto(weight: 2))
        XCTAssertFalse(engine.columns(in: workspaceId).contains { $0.windowNodes.isEmpty })

        switchScreen(to: laptop)

        XCTAssertEqual(order(), laptopOrder)
        XCTAssertEqual(widths(), laptopWidths)
    }

    func testANewWindowWithNothingBeforeItGoesBeforeTheColumnAfterIt() {
        setUpEngine(on: laptop)
        open(1 ... 2)
        switchScreen(to: large)
        switchScreen(to: laptop)
        open(3 ... 3)
        engine.root(for: workspaceId)!.insertChild(column(3), at: 0)
        XCTAssertEqual(order(), tokens([[3], [1], [2]]))

        switchScreen(to: large)

        XCTAssertEqual(order(), tokens([[3], [1], [2]]))
    }

    func testRestoredWidthsMoveToTheNearestWidthWhenDivisionsChanged() {
        buildLargeStrip()
        switchScreen(to: laptop)
        // The large screen now divides into quarters only.
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = ScreenProfile(kind: .large, divisions: .normalized([4]))
        engine.updateMonitorSettings(settings, for: large.monitor.id)

        switchScreen(to: large)

        // 1/3 → 1/4, 1/2 stays, 2/3 → 3/4.
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
        XCTAssertEqual(widths(), [.proportion(0.25), .proportion(0.5), .proportion(0.25), .proportion(0.75)])
        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [0, 1, 0, 2])
    }

    func testSameScreenWithANewModeKeepsTheArrangementAndOnlyFixesWidths() {
        buildLargeStrip()
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = ScreenProfile(kind: .external, divisions: .normalized([4]))
        engine.updateMonitorSettings(settings, for: large.monitor.id)

        let change = switchScreen(to: large)

        XCTAssertEqual(change, .revalidate)
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
        XCTAssertEqual(widths(), [.proportion(0.25), .proportion(0.5), .proportion(0.25), .proportion(0.75)])
    }

    func testSameScreenWithValidWidthsLeavesTheStripAlone() {
        buildLargeStrip()

        XCTAssertNil(switchScreen(to: large))
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
    }

    func testADisplayChangeDuringALiveMoveStillFitsWidthsToTheNewScreen() {
        buildLargeStrip()
        column(3).width = .proportion(0.25)
        // The strip held a live drop when the display changed, so nothing was captured on departure.
        let departure = ScreenDeparture(workspaceId: workspaceId, screen: large.identity, arrangement: nil)
        assign(to: laptop)

        let change = memory.arrive(departure, on: laptop.identity, engine: engine)

        XCTAssertEqual(change, .revalidate)
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]), "the strip is not rearranged")
        XCTAssertEqual(column(3).width, .proportion(1.0 / 3.0), "a width the laptop does not offer moves to the nearest")
        XCTAssertTrue(memory.store.screens.isEmpty, "nothing is saved from a strip in the middle of a drag")
    }

    func testADisplayChangeDuringALiveMoveWithValidWidthsChangesNothing() {
        buildLargeStrip()
        let departure = ScreenDeparture(workspaceId: workspaceId, screen: large.identity, arrangement: nil)
        assign(to: laptop)

        XCTAssertNil(memory.arrive(departure, on: laptop.identity, engine: engine))
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
    }

    func testNoDisplaySavesAndRestoresNothing() {
        buildLargeStrip()

        XCTAssertNil(switchScreen(to: nil))

        XCTAssertTrue(memory.store.screens.isEmpty)
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
    }

    func testAQuickFlapEndsWithTheFirstScreensArrangementIntact() {
        buildLargeStrip()
        let largeWidths = widths()

        switchScreen(to: laptop)
        switchScreen(to: large)

        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
        XCTAssertEqual(widths(), largeWidths)
        XCTAssertEqual(window(1).height, .auto(weight: 2))
    }

    func testAScreenIsForgottenOnceNoneOfItsWindowsIsOpen() {
        setUpEngine(on: large)
        open(1 ... 2)
        switchScreen(to: laptop)
        XCTAssertEqual(memory.store.screens, [large.identity])

        close(1)
        close(2)
        open(3 ... 3)
        switchScreen(to: large)

        // The large screen held only closed windows, so it is used as if for the first time.
        XCTAssertEqual(memory.store.screens, [laptop.identity])
        XCTAssertEqual(widths(), [.proportion(1.0 / 3.0)])
    }

    // MARK: - Re-tile all

    func testRetileAllIsOneUndoStepThatRestoresTheExactPreviousStrip() {
        buildLargeStrip()
        let before = engine.layoutSnapshot(in: workspaceId, focused: nil)!

        let step = memory.retile(on: large.identity, engine: engine, workspaceId: workspaceId, focused: token(3))

        XCTAssertEqual(step?.focused, token(3))
        // Reading order 2, 1, 3, 5, 4, 6 paired, the first of each pair on top.
        XCTAssertEqual(order(), tokens([[1, 2], [5, 3], [6, 4]]))
        XCTAssertEqual(widths(), Array(repeating: .proportion(1.0 / 3.0), count: 3))
        XCTAssertTrue(engine.columns(in: workspaceId).allSatisfy { $0.displayMode == .normal })
        XCTAssertEqual(window(1).height, .default)

        XCTAssertNotNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: token(3)))

        XCTAssertTrue(engine.layoutSnapshot(in: workspaceId, focused: nil)!.hasSameLayout(as: before))
        XCTAssertEqual(order(), tokens([[1, 2], [3], [4, 5], [6]]))
        XCTAssertEqual(column(4).displayMode, .tabbed)
        XCTAssertEqual(window(1).height, .auto(weight: 2))
        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil), "one step, not one per column")
    }

    func testRetileAllReplacesTheScreensSavedArrangement() {
        buildLargeStrip()
        switchScreen(to: laptop)
        switchScreen(to: large)
        XCTAssertEqual(memory.store.arrangement(for: large.identity).map(ScreenArrangement.windows(of:))?.count, 6)

        memory.retile(on: large.identity, engine: engine, workspaceId: workspaceId, focused: nil)

        XCTAssertEqual(
            memory.store.arrangement(for: large.identity)?.columns.map(\.windows),
            tokens([[1, 2], [5, 3], [6, 4]])
        )
        switchScreen(to: laptop)
        switchScreen(to: large)
        XCTAssertEqual(order(), tokens([[1, 2], [5, 3], [6, 4]]))
    }

    func testRetileAllOnAnArrangedStripChangesNothing() {
        setUpEngine(on: laptop)
        open(1 ... 3)

        XCTAssertNil(memory.retile(on: laptop.identity, engine: engine, workspaceId: workspaceId, focused: nil))
        XCTAssertNil(engine.stepLayoutHistory(.undo, in: workspaceId, focused: nil))
    }

    private nonisolated static func monitor(displayId: CGDirectDisplayID, width: CGFloat, uuid: String) -> Monitor {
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
