// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
@testable import OmniWM
import XCTest

@MainActor
final class CommandPaletteShellModesTests: XCTestCase {
    func testShowResultsOnOpenExpandsMenuModeAtItsLoadingRow() async throws {
        _ = NSApplication.shared
        let app = NSRunningApplication.current
        let items = [
            MenuItemModel(
                title: "Build",
                fullPath: "Product > Build",
                keyboardShortcut: "⌘B",
                axElement: AXUIElementCreateApplication(app.processIdentifier),
                parentTitles: ["Product"]
            )
        ]
        let fixture = CommandPaletteFocusFixture(initialMode: .menu) { environment in
            environment.frontmostApplication = { app }
            environment.runningApplication = { $0 == app.processIdentifier ? app : nil }
            environment.ownBundleIdentifier = { "org.example.palette-open-expanded-menu-test" }
            environment.fetchMenuItems = { _ in items }
        }
        defer { fixture.cleanup() }
        fixture.controller.settings.commandPalette.openExpanded = true

        _ = try fixture.show(mode: .menu)

        XCTAssertTrue(fixture.palette.isExpanded)
        XCTAssertEqual(snapshot(fixture).state, "loading")
        let shell = try XCTUnwrap(fixture.palette.presentation.shell)
        let loaded = expectation(description: "The expanded palette draws the fetched Menu rows")
        let previous = shell.onTree
        defer { shell.onTree = previous }
        shell.onTree = {
            previous?()
            guard shell.published?.rows.map(\.title) == items.map(\.title), shell.drawsPublishedList() else { return }
            shell.onTree = previous
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: failureBound)
        XCTAssertTrue(fixture.palette.isExpanded)
    }

    func testMenuLoadingRowsPreserveParentPathsShortcutsAndFiltering() async throws {
        _ = NSApplication.shared
        let app = NSRunningApplication.current
        let element = AXUIElementCreateApplication(app.processIdentifier)
        let items = [
            MenuItemModel(
                title: "Build",
                fullPath: "Product > Build",
                keyboardShortcut: "⌘B",
                axElement: element,
                parentTitles: ["Product"]
            ),
            MenuItemModel(
                title: "Run",
                fullPath: "Product > Run",
                keyboardShortcut: "⌘R",
                axElement: element,
                parentTitles: ["Product"]
            )
        ]
        let fixture = CommandPaletteFocusFixture(initialMode: .menu) { environment in
            environment.frontmostApplication = { app }
            environment.runningApplication = { $0 == app.processIdentifier ? app : nil }
            environment.ownBundleIdentifier = { "org.example.palette-shell-mode-test" }
            environment.fetchMenuItems = { _ in items }
        }
        defer { fixture.cleanup() }
        _ = try fixture.show(mode: .menu)
        fixture.palette.expandResults()
        XCTAssertNotNil(fixture.palette.presentation.shell)
        XCTAssertEqual(snapshot(fixture).state, "loading")
        let shell = try XCTUnwrap(fixture.palette.presentation.shell)
        let loaded = expectation(description: "The shell draws the fetched Menu rows")
        let previous = shell.onTree
        defer { shell.onTree = previous }
        shell.onTree = {
            previous?()
            guard shell.published?.rows.map(\.title) == items.map(\.title), shell.drawsPublishedList() else { return }
            shell.onTree = previous
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: failureBound)
        let data = snapshot(fixture)
        XCTAssertEqual(data.rows.map(\.kind), Array(repeating: .menu, count: items.count))
        XCTAssertEqual(data.rows.map(\.subtitle), items.map { $0.parentTitles.joined(separator: " > ") })
        XCTAssertEqual(data.rows.flatMap(\.badges).map(\.text), items.compactMap(\.keyboardShortcut))
        fixture.palette.searchText = "Run"
        XCTAssertEqual(snapshot(fixture).rows.map(\.title), [items[1].title])
        fixture.palette.performShellCommand("activate menu-" + items[0].id.uuidString)
        XCTAssertTrue(fixture.palette.isVisible)
    }

    func testLauncherPaletteShowsFiltersAndSavedCommandsInTheShellTree() throws {
        var entry = LauncherEntry()
        entry.name = "Build Project"
        entry.command = "swift build"
        let finder = LauncherApplicationResult(
            bundleURL: URL(fileURLWithPath: ApplicationCatalogFilter.finderPath),
            bundleIdentifier: "com.apple.finder", displayName: "Finder"
        )
        let fixture = CommandPaletteFocusFixture(initialMode: .applications) { environment in
            environment.submitApplicationSearch = { _, _, _, generation, publish in
                publish(generation, [LauncherSection(id: .all, title: LauncherFilter.apps.title, items: [finder])], [])
            }
            environment.stopApplicationSearch = {}
        }
        defer { fixture.cleanup() }
        fixture.controller.settings.launcher.entries = [entry]
        _ = try fixture.show(mode: .applications)
        let shell = try XCTUnwrap(fixture.palette.presentation.shell)
        let names = [entry.name, finder.displayName]
        try awaitPaletteTree(shell) {
            let rows = (shell.published?.rows ?? []).flatMap { $0.kind == .gridRow ? $0.cells : [$0] }
            return names.allSatisfy { name in rows.contains { $0.title == name } } && shell.drawsPublishedList()
        }
        let data = snapshot(fixture)
        let launcher = try XCTUnwrap(data.launcher)
        XCTAssertEqual(launcher.filters.map(\.id), LauncherFilter.allCases.map(\.rawValue))
        let text = try XCTUnwrap(shell.surface.text)
        let layout = shell.surface.layout
        let strings = layout.core.elements { _ in true }.map { text.string(layout.core.content(of: $0).text) }
        let add = try XCTUnwrap(launcher.add)
        for title in LauncherFilter.allCases.map(\.title) + names + [add.title] {
            XCTAssertTrue(strings.contains { $0.localizedCaseInsensitiveContains(title) }, title)
        }
        let actions = layout.core.elements { $0.action != 0 }.map { text.string(layout.core.content(of: $0).action) }
        XCTAssertTrue(actions.contains("palette menu " + CommandPaletteController.shellLauncherAddTarget))
    }

    private func snapshot(_ fixture: CommandPaletteFocusFixture, whole: Bool = false) -> ShellCommandPaletteData {
        let size = CGSize(
            width: CommandPalettePanel.width,
            height: whole ? CGFloat(HotkeyCategory.allCases.count)
                * CommandPalettePanel.expandedHeight : CommandPalettePanel.expandedHeight
        )
        return fixture.palette.shellData(size: size)
    }

}
