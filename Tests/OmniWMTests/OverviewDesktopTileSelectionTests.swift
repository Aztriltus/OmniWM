// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// In Overview the desktop tile can be selected like a window, so an empty tile can be stepped wider or narrower.
@MainActor
final class OverviewDesktopTileSelectionTests: XCTestCase {
    private let screenFrame = CGRect(x: 0, y: 0, width: 1_600, height: 1_000)
    private let descriptor = WorkspaceDescriptor(name: "Strip")

    /// Handles compare by identity, so each window keeps one.
    private var handles: [Int: WindowHandle] = [:]

    private func handle(_ id: Int) -> WindowHandle {
        if let existing = handles[id] { return existing }
        let made = WindowHandle(id: WindowToken(pid: pid_t(70_000 + id), windowId: 70_000 + id))
        handles[id] = made
        return made
    }

    /// Columns [1] [desktop tile, empty or holding `member`] [2], one line.
    private func layout(member: Int? = nil, searchQuery: String = "") -> OverviewLayout {
        var windows: [WindowHandle: OverviewWindowLayoutData] = [:]
        func add(_ id: Int, at frame: CGRect, title: String) -> NiriOverviewTileSnapshot {
            let token = handle(id).id
            windows[handle(id)] = OverviewWindowLayoutData(
                token: token, workspaceId: descriptor.id, title: title, appName: "App", appIcon: nil, frame: frame
            )
            return NiriOverviewTileSnapshot(token: token, preferredHeight: frame.height, stripFrame: frame)
        }
        let left = CGRect(x: 0, y: 0, width: 500, height: 700)
        let tile = CGRect(x: 512, y: 0, width: 300, height: 700)
        let right = CGRect(x: 824, y: 0, width: 500, height: 700)
        let members = member.map { [add($0, at: tile.insetBy(dx: 50, dy: 200), title: "Floating")] } ?? []
        let snapshot = NiriOverviewWorkspaceSnapshot(
            workspaceId: descriptor.id,
            columns: [
                NiriOverviewColumnSnapshot(
                    index: 0, widthWeight: 1, preferredWidth: 500,
                    tiles: [add(1, at: left, title: "Left")], stripFrame: left
                ),
                NiriOverviewColumnSnapshot(
                    index: 1, widthWeight: 1, preferredWidth: 300, tiles: members, stripFrame: tile,
                    isDesktopTile: true
                ),
                NiriOverviewColumnSnapshot(
                    index: 2, widthWeight: 1, preferredWidth: 500,
                    tiles: [add(2, at: right, title: "Right")], stripFrame: right
                )
            ]
        )
        return OverviewLayoutCalculator(screenFrame: screenFrame, scale: 1).calculateLayout(
            workspaces: [OverviewWorkspaceLayoutItem(id: descriptor.id, name: descriptor.name, isActive: true)],
            windows: windows,
            niriSnapshotsByWorkspace: [descriptor.id: snapshot],
            searchQuery: searchQuery
        )
    }

    private var tile: OverviewSelection {
        .desktopTile(descriptor.id)
    }

    func testTheEmptyTileIsSelectableInStripOrder() {
        let layout = layout()

        XCTAssertEqual(
            OverviewNavigation.selections(in: layout, searching: false),
            [.window(handle(1)), tile, .window(handle(2))]
        )
        XCTAssertEqual(tile.frame(in: layout), layout.desktopTileFrame(in: descriptor.id))
        XCTAssertNotNil(tile.frame(in: layout))
    }

    func testTabStepsThroughTheTile() {
        let layout = layout()

        let fromLeft = OverviewNavigation.cycledSelection(
            in: layout, from: .window(handle(1)), forward: true, searching: false
        )
        XCTAssertEqual(fromLeft, tile)
        XCTAssertEqual(
            OverviewNavigation.cycledSelection(in: layout, from: tile, forward: true, searching: false),
            .window(handle(2))
        )
        XCTAssertEqual(
            OverviewNavigation.cycledSelection(in: layout, from: tile, forward: false, searching: false),
            .window(handle(1))
        )
    }

    func testArrowsStepOntoAndOffTheTile() {
        let layout = layout()

        XCTAssertEqual(
            OverviewNavigation.nextSelection(in: layout, from: .window(handle(1)), direction: .right, searching: false),
            tile
        )
        XCTAssertEqual(
            OverviewNavigation.nextSelection(in: layout, from: tile, direction: .right, searching: false),
            .window(handle(2))
        )
        XCTAssertEqual(
            OverviewNavigation.nextSelection(in: layout, from: tile, direction: .left, searching: false),
            .window(handle(1))
        )
        XCTAssertEqual(
            OverviewNavigation.nextSelection(in: layout, from: .window(handle(2)), direction: .left, searching: false),
            tile
        )
    }

    func testATileWithAWindowComesBeforeItsWindowAndTheWindowDoesNotStepOutToItsOwnTile() {
        let layout = layout(member: 10)

        XCTAssertEqual(
            OverviewNavigation.selections(in: layout, searching: false),
            [.window(handle(1)), tile, .window(handle(10)), .window(handle(2))]
        )
        let fromMember = OverviewNavigation.nextSelection(
            in: layout, from: .window(handle(10)), direction: .right, searching: false
        )
        XCTAssertEqual(fromMember, .window(handle(2)))
    }

    func testSearchingLeavesTheTileOut() {
        let layout = layout(searchQuery: "Right")

        XCTAssertEqual(OverviewNavigation.selections(in: layout, searching: true), [.window(handle(2))])
    }
}
