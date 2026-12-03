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

    private func float(_ id: Int, at frame: CGRect, focused: Int? = nil) {
        engine.addDesktopTileWindow(
            token: token(id), arrivalSize: nil, to: workspaceId, focusedToken: focused.map(token)
        )
        window(id).tileFrame = frame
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

    func testTheTileAndItsWindowsPlacesSurviveLargeToLaptopToLarge() throws {
        setUp(on: large)
        open(1 ... 3)
        let onLarge = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        float(10, at: onLarge, focused: 1)
        tile?.width = .proportion(2.0 / 3.0)
        XCTAssertEqual(order(), [[1], [-1, 10], [2], [3]])

        // First use of the laptop: the tile keeps its place and its windows' places, at the laptop's opening width.
        switchScreen(to: laptop)
        XCTAssertEqual(order(), [[1], [-1, 10], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(1))
        XCTAssertEqual(window(10).tileFrame, onLarge)

        // On the laptop: move the window, move the tile to the end, and float a new window.
        let onLaptop = CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        window(10).tileFrame = onLaptop
        engine.root(for: workspaceId)!.insertChild(tile!, at: 3)
        float(11, at: CGRect(x: 0, y: 0, width: 0.4, height: 0.2))
        XCTAssertEqual(order(), [[1], [2], [3], [-1, 10, 11]])

        switchScreen(to: large)

        XCTAssertEqual(order(), [[1], [-1, 10, 11], [2], [3]])
        XCTAssertEqual(tile?.width, .proportion(2.0 / 3.0))
        XCTAssertEqual(window(10).tileFrame, onLarge)
        // The window floated on the laptop is centred in the tile at its size.
        let centred = try XCTUnwrap(window(11).tileFrame)
        XCTAssertEqual(centred.minX, 0.3, accuracy: 1e-9)
        XCTAssertEqual(centred.minY, 0.4, accuracy: 1e-9)
        XCTAssertEqual(centred.width, 0.4, accuracy: 1e-9)
        XCTAssertEqual(centred.height, 0.2, accuracy: 1e-9)

        switchScreen(to: laptop)

        XCTAssertEqual(order(), [[1], [2], [3], [-1, 10, 11]])
        XCTAssertEqual(tile?.width, .proportion(1))
        XCTAssertEqual(window(10).tileFrame, onLaptop)
    }

    func testAFloatingWindowOpenedWhereTheOtherScreenHadNoTileOpensOne() {
        setUp(on: large)
        open(1 ... 2)
        switchScreen(to: laptop)
        float(10, at: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), focused: 1)
        XCTAssertEqual(order(), [[1], [-1, 10], [2]])

        switchScreen(to: large)

        XCTAssertEqual(order(), [[1], [-1, 10], [2]])
        XCTAssertEqual(tile?.width, .proportion(1.0 / 3.0))
        XCTAssertEqual(window(10).tileFrame, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    func testAWindowThatStoppedFloatingIsNotPutBackInTheTile() {
        setUp(on: large)
        open(1 ... 2)
        float(10, at: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), focused: 1)
        switchScreen(to: laptop)
        // Mod+G on the laptop tiles 10.
        engine.syncWindows([1, 2, 10].map(token), in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])
        XCTAssertEqual(order(), [[1], [10], [2]])

        switchScreen(to: large)

        XCTAssertNil(tile)
        XCTAssertEqual(Set(order().flatMap(\.self)), [1, 2, 10])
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
