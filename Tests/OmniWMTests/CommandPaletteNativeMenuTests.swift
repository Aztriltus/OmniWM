// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import OmniWM
import XCTest

@MainActor
final class CommandPaletteNativeMenuTests: XCTestCase {
    private final class FlippedView: NSView {
        override var isFlipped: Bool {
            true
        }
    }

    func testModeMenuUsesModeOrderHintsAvailabilityAndSelection() throws {
        let selected = CommandPaletteMode.menu
        let items = CommandPaletteNativeMenu.modes(selected: selected, menuAvailable: false)
        let selectedActions = actions(in: items)
        XCTAssertEqual(selectedActions, CommandPaletteMode.allCases.map { .mode($0) })
        for (mode, item) in zip(CommandPaletteMode.allCases, items) {
            guard case let .action(title, action, enabled, checked) = item else {
                return XCTFail("Every mode is an action")
            }
            XCTAssertEqual(action, .mode(mode))
            XCTAssertTrue(title.contains(mode.localizedDisplayName))
            let chord = try CommandPaletteTestShortcuts.chord(.mode(mode))
            XCTAssertTrue(title.contains(chord.displayString))
            XCTAssertEqual(enabled, mode != .menu)
            XCTAssertEqual(checked, mode == selected)
        }
        XCTAssertFalse(items.contains(.separator))
    }

    func testDisabledModesStayOutOfThePickerAndIgnoreDirectOpenCommands() throws {
        let disabled: [CommandPaletteMode] = [.menu, .applications, .files]
        let explicitMode = try XCTUnwrap(disabled.first)
        let restoredMode = try XCTUnwrap(disabled.last)
        let fixture = CommandPaletteFocusFixture(initialMode: restoredMode)
        defer { fixture.cleanup() }
        let names = disabled.map { "'\($0.rawValue)'" }.joined(separator: ", ")
        let source = "return { commandPalette = { disabledModes = { \(names) } } }"
        let config = try SettingsLuauFixture.decode(Data(source.utf8))
        let settings = fixture.controller.settings.commandPalette
        settings.apply(config.commandPalette)
        fixture.palette.toggle(wmController: fixture.controller, mode: explicitMode)
        XCTAssertFalse(fixture.palette.isVisible)

        let enabled = CommandPaletteMode.allCases.filter { !disabled.contains($0) }
        let navigable = enabled.filter { $0 != .menu }
        let initial = try XCTUnwrap(navigable.first)
        let next = try XCTUnwrap(navigable.dropFirst().first)
        _ = try fixture.show()
        XCTAssertEqual(fixture.palette.selectedMode, initial)
        fixture.palette.expandResults()
        let expandedSize = fixture.palette.presentation.shellLayoutSize(expanded: true)
        XCTAssertEqual(fixture.palette.shellData(size: expandedSize).modes.map(\.id), enabled.map(\.rawValue))
        XCTAssertEqual(actions(in: fixture.palette.shellMenuItems(for: "modes")), enabled.map { .mode($0) })

        for (action, expected) in [(PaletteShortcut.nextGroup, next), (.previousGroup, initial)] {
            let tab = try CommandPaletteTestShortcuts.event(action, characters: "\t")
            XCTAssertTrue(fixture.palette.handleKeyDown(tab))
            XCTAssertEqual(fixture.palette.selectedMode, expected)
        }

        fixture.palette.toggle(wmController: fixture.controller, mode: restoredMode)
        XCTAssertTrue(fixture.palette.isVisible)
        XCTAssertEqual(fixture.palette.selectedMode, initial)
        settings.disabledModes.removeAll { $0 == restoredMode }
        let updated = CommandPaletteMode.allCases.filter { $0 == restoredMode || !disabled.contains($0) }
        XCTAssertEqual(fixture.palette.shellData(size: expandedSize).modes.map(\.id), updated.map(\.rawValue))
        XCTAssertEqual(actions(in: fixture.palette.shellMenuItems(for: "modes")), updated.map { .mode($0) })
    }

    func testDisablingEveryModeLeavesThePaletteClosedWithoutCapturingFocus() {
        var capturedFocus = false
        let fixture = CommandPaletteFocusFixture {
            $0.frontmostApplication = {
                capturedFocus = true
                return nil
            }
        }
        defer { fixture.cleanup() }
        fixture.controller.settings.commandPalette.disabledModes = CommandPaletteMode.allCases
        fixture.palette.toggle(wmController: fixture.controller)
        XCTAssertFalse(fixture.palette.isVisible)
        XCTAssertNil(fixture.palette.presentation.panel)
        XCTAssertFalse(capturedFocus)
    }

    func testNativeMenuCarriesTypedActionsAndDeclaredAvailability() throws {
        _ = NSApplication.shared
        let presenter = CommandPaletteNativeMenu()
        let entries: [CommandPaletteNativeMenu.Item] = [
            .action("Available", .mode(.windows), checked: true),
            .separator,
            .action("Unavailable", .mode(.menu), enabled: false)
        ]
        let menu = presenter.makeMenu(entries)
        XCTAssertFalse(menu.autoenablesItems)
        XCTAssertEqual(menu.items.count, entries.count)
        var actionIndex = 0
        for (entry, native) in zip(entries, menu.items) {
            switch entry {
            case let .action(title, _, enabled, checked):
                XCTAssertEqual(native.title, title)
                XCTAssertEqual(native.tag, actionIndex)
                XCTAssertEqual(native.isEnabled, enabled)
                XCTAssertEqual(native.state, checked ? .on : .off)
                XCTAssertTrue(native.target === presenter)
                XCTAssertNotNil(native.action)
                actionIndex += 1
            case .separator:
                XCTAssertTrue(native.isSeparatorItem)
            }
        }
        XCTAssertFalse(presenter.isTracking)
        presenter.cancel()
        XCTAssertFalse(presenter.isTracking)
    }

    func testMenuAnchorUsesTheClickedControlInItsSurfaceCoordinates() throws {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 140, y: 180, width: 500, height: 400),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let root = NSView(frame: CGRect(origin: .zero, size: window.frame.size))
        let view = FlippedView(frame: CGRect(x: 20, y: 30, width: 300, height: 200))
        window.contentView = root
        root.addSubview(view)
        let control = CGRect(x: 25, y: 35, width: 50, height: 24)
        let screen = window.convertToScreen(view.convert(control, to: nil))
        let anchor = ShellAnchor(frame: screen, level: .normal)
        XCTAssertEqual(
            CommandPaletteNativeMenu.location(for: anchor, in: view),
            CGPoint(x: control.minX, y: control.maxY)
        )
        XCTAssertNil(CommandPaletteNativeMenu.location(for: anchor, in: NSView()))
    }

    private func actions(in items: [CommandPaletteNativeMenu.Item]) -> [CommandPaletteNativeMenu.Action] {
        items.compactMap { item in
            guard case let .action(_, action, _, _) = item else { return nil }
            return action
        }
    }

}
