// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class NiriDesktopTileArrangementTests: XCTestCase {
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

    private func window(_ id: Int) -> NiriWindow {
        engine.findNode(for: token(id), in: workspaceId)!
    }

    private var tile: NiriContainer? {
        engine.desktopTile(in: workspaceId)
    }

    private func order() -> [[Int]] {
        engine.columns(in: workspaceId).map { column in
            let ids = column.windowNodes.map(\.token.windowId)
            return column.isDesktopTile ? [-1] + ids : ids
        }
    }

    private func open(_ ids: ClosedRange<Int>) {
        for id in ids {
            _ = engine.addWindow(token: token(id), to: workspaceId, afterSelection: nil)
        }
    }

    private let quartered = Screen(
        monitor: monitor(displayId: 3, width: 2_560, uuid: "33333333-3333-3333-3333-333333333333"),
        profile: ScreenProfile(kind: .external, divisions: .normalized([2, 3, 4]))
    )

    private func float(_ id: Int, at frame: CGRect) {
        engine.addDesktopTileWindow(token: token(id), arrivalSize: nil, to: workspaceId)
        window(id).tileFrame = frame
    }

    /// A sync as the app runs it, which keeps the desktop tile on the strip.
    private func sync(_ ids: [Int]) {
        engine.syncWindows(ids.map(token), in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])
    }

    private func moveTile(to index: Int) {
        engine.root(for: workspaceId)!.insertChild(tile!, at: index)
    }

    private func setUp(on screen: Screen) {
        engine.isMutationSanctioned = true
        for target in [large, laptop, quartered] {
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

    private func switchScreen(to screen: Screen) {
        let departure = memory.depart(from: current?.identity, engine: engine, workspaceId: workspaceId, focused: nil)
        assign(to: screen)
        current = screen
        _ = memory.arrive(departure, on: screen.identity, engine: engine)
    }

    func testATileMadeBeforeItsScreenWasKnownTakesTheOpeningWidthOfThatScreensProfile() {
        let opensAtAQuarter = ScreenProfile(
            kind: .external, divisions: .normalized([2, 3, 4]), openingWidth: ScreenFraction(1, 4)
        )
        engine.isMutationSanctioned = true
        _ = engine.ensureMonitor(for: quartered.monitor.id, monitor: quartered.monitor, orientation: .horizontal)
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = opensAtAQuarter
        engine.updateMonitorSettings(settings, for: quartered.monitor.id)

        // First launch: the tile is made before the workspace-to-monitor map exists, so from the global profile.
        engine.ensureDesktopTile(in: workspaceId)
        XCTAssertEqual(tile?.width, .proportion(CGFloat(ScreenFraction(1, 2).value)))

        assign(to: quartered)

        XCTAssertEqual(tile?.width, .proportion(0.25), "the screen's opening width")
        XCTAssertEqual(tile?.presetWidthIdx, opensAtAQuarter.index(of: 0.25))
    }

    func testATileTheUserAlreadyResizedKeepsItsWidthWhenTheScreenBecomesKnown() {
        engine.isMutationSanctioned = true
        _ = engine.ensureMonitor(for: quartered.monitor.id, monitor: quartered.monitor, orientation: .horizontal)
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = ScreenProfile(
            kind: .external, divisions: .normalized([2, 3, 4]), openingWidth: ScreenFraction(1, 3)
        )
        engine.updateMonitorSettings(settings, for: quartered.monitor.id)
        engine.ensureDesktopTile(in: workspaceId)
        tile?.width = .proportion(0.25)

        assign(to: quartered)

        XCTAssertEqual(tile?.width, .proportion(0.25))
    }

    func testTheTileIsAlignedOnceAndALaterSettingsRefreshLeavesItsWidthAlone() {
        engine.isMutationSanctioned = true
        _ = engine.ensureMonitor(for: laptop.monitor.id, monitor: laptop.monitor, orientation: .horizontal)
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = laptop.profile
        engine.updateMonitorSettings(settings, for: laptop.monitor.id)
        // Made before the screen was known, at the fallback's opening width (1/2); the laptop opens at the full width.
        engine.ensureDesktopTile(in: workspaceId)
        XCTAssertEqual(tile?.width, .proportion(CGFloat(ScreenFraction(1, 2).value)))
        assign(to: laptop)
        XCTAssertEqual(tile?.width, .proportion(1))
        XCTAssertNil(tile?.desktopTileInitialShare, "aligned once, then forgotten")

        // Quarters are switched on: every menu change refreshes the screen's settings. The full width is still offered.
        settings.screenProfile = ScreenProfile(kind: .laptop, divisions: .normalized([2, 3, 4]))
        engine.updateMonitorSettings(settings, for: laptop.monitor.id)

        XCTAssertEqual(tile?.width, .proportion(1), "not pulled to another width")
    }

    func testADisplayEventThatOnlyRenamesTheScreenKeepsTheTilesWidth() {
        let byName = Screen(
            monitor: Monitor(
                id: laptop.monitor.id, displayId: laptop.monitor.displayId, frame: laptop.monitor.frame,
                visibleFrame: laptop.monitor.visibleFrame, hasNotch: false, name: laptop.monitor.name
            ),
            profile: laptop.profile
        )
        setUp(on: laptop)
        sync([1, 2])
        // An earlier moment when the laptop read by name left an arrangement with the narrow tile under that name.
        var departure = memory.depart(
            from: laptop.identity, engine: engine, workspaceId: workspaceId, focused: nil, displayId: 2
        )
        _ = memory.arrive(departure, on: byName.identity, engine: engine)
        departure = memory.depart(from: byName.identity, engine: engine, workspaceId: workspaceId, focused: nil)
        _ = memory.arrive(departure, on: laptop.identity, engine: engine)
        tile?.width = .proportion(2.0 / 3.0)

        // The same display reads by name again (no UUID for a moment). It is the same display: nothing is restored.
        departure = memory.depart(
            from: laptop.identity, engine: engine, workspaceId: workspaceId, focused: nil, displayId: 2
        )
        _ = memory.arrive(departure, on: byName.identity, displayId: 2, engine: engine)

        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
    }

    func testTheTileAndItsWindowsPlacesSurviveLargeToLaptopToLarge() throws {
        setUp(on: large)
        open(1 ... 3)
        let onLarge = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        float(10, at: onLarge)
        moveTile(to: 1)
        tile?.width = .proportion(2.0 / 3.0)
        XCTAssertEqual(order(), [[1], [-1, 10], [2], [3]])

        // First use of the laptop: the tile keeps its place, its width (the laptop has 2/3 too) and its windows'
        // places.
        switchScreen(to: laptop)
        XCTAssertEqual(order(), [[1], [-1, 10], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
        XCTAssertEqual(window(10).tileFrame, onLarge)

        // On the laptop: move the window, move the tile to the end, narrow it, and float a new window.
        let onLaptop = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        window(10).tileFrame = onLaptop
        moveTile(to: 3)
        tile?.width = .proportion(0.5)
        float(11, at: CGRect(x: 0, y: 0, width: 0.4, height: 0.2))
        XCTAssertEqual(order(), [[1], [2], [3], [-1, 10, 11]])

        switchScreen(to: large)

        XCTAssertEqual(order(), [[1], [-1, 10, 11], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
        XCTAssertEqual(window(10).tileFrame, onLarge)
        // The window floated on the laptop is placed afresh, centred in the tile at its size, at the next layout.
        XCTAssertNil(window(11).tileFrame)
        XCTAssertEqual(window(11).tileArrivalSize, CGSize(width: 0.4, height: 0.2))
        XCTAssertNil(window(11).tileArrivalOrigin)

        switchScreen(to: laptop)

        XCTAssertEqual(order(), [[1], [2], [3], [-1, 10, 11]])
        XCTAssertEqual(tile?.width, .proportion(0.5))
        XCTAssertEqual(window(10).tileFrame, onLaptop)
    }

    func testTheEmptyTilesPlaceAndWidthSurviveLargeToLaptopToLarge() {
        setUp(on: large)
        sync([1, 2, 3])
        XCTAssertEqual(order(), [[-1], [1], [2], [3]])
        moveTile(to: 2)
        tile?.width = .proportion(0.5)

        // First use of the laptop derives from the large screen: same place, same width.
        switchScreen(to: laptop)
        XCTAssertEqual(order(), [[1], [2], [-1], [3]])
        XCTAssertEqual(tile?.width, .proportion(0.5))

        moveTile(to: 0)
        tile?.width = .proportion(1)

        switchScreen(to: large)
        XCTAssertEqual(order(), [[1], [2], [-1], [3]])
        XCTAssertEqual(tile?.width, .proportion(0.5))

        switchScreen(to: laptop)
        XCTAssertEqual(order(), [[-1], [1], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(1))
    }

    func testFirstUseOfAScreenWithoutTheTilesWidthGivesItTheNarrowestWidth() {
        setUp(on: quartered)
        sync([1, 2])
        tile?.width = .proportion(0.25)

        switchScreen(to: laptop)

        XCTAssertEqual(order(), [[-1], [1], [2]])
        XCTAssertEqual(tile?.width, .proportion(1.0 / 3.0))
    }

    func testAStripHoldingOnlyTheEmptyTileIsRemembered() {
        setUp(on: large)
        sync([])
        tile?.width = .proportion(0.5)

        switchScreen(to: laptop)
        XCTAssertEqual(order(), [[-1]])
        XCTAssertEqual(tile?.width, .proportion(0.5))
        tile?.width = .proportion(1)

        switchScreen(to: large)

        XCTAssertEqual(order(), [[-1]])
        XCTAssertEqual(tile?.width, .proportion(0.5))
    }

    func testAWindowThatStoppedFloatingIsNotPutBackInTheTile() {
        setUp(on: large)
        sync([1, 2])
        float(10, at: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        switchScreen(to: laptop)
        // Mod+G on the laptop tiles 10.
        sync([1, 2, 10])
        XCTAssertEqual(order(), [[-1], [10], [1], [2]])

        switchScreen(to: large)

        XCTAssertNotNil(tile)
        XCTAssertTrue(tile?.windowNodes.isEmpty == true)
        XCTAssertEqual(Set(order().flatMap(\.self)), [-1, 1, 2, 10])
    }

    func testDerivingAOneRowScreenNeverSplitsTheTile() {
        let arrangement = NiriLayoutSnapshot(
            columns: [
                NiriLayoutSnapshot.Column(
                    id: NodeId(),
                    windows: [token(10), token(11)],
                    sizing: NiriColumnSizing(
                        sizing: engine.initialContainerSizingState(for: 0.5),
                        fittedWidth: nil,
                        fittedHeight: nil,
                        windows: [:]
                    ),
                    displayMode: .normal,
                    activeTile: 0,
                    isDesktopTile: true,
                    tileFrames: [token(10): CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)]
                )
            ],
            manualWidthColumnCount: nil,
            manualHeightColumnCount: nil,
            focused: nil
        )

        let derived = ScreenArrangement.derived(from: arrangement, for: laptop.profile)

        XCTAssertEqual(derived.columns.count, 1)
        XCTAssertTrue(derived.columns[0].isDesktopTile)
        XCTAssertEqual(derived.columns[0].windows, [token(10), token(11)])
        XCTAssertEqual(derived.columns[0].tileFrames, arrangement.columns[0].tileFrames)
        // 1/2 is one of the laptop's widths, so the tile keeps it.
        XCTAssertEqual(derived.columns[0].sizing.sizing.width, .proportion(0.5))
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
