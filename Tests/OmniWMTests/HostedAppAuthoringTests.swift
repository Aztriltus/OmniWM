// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import OmniWMIPC
import XCTest

@MainActor
final class HostedAppAuthoringTests: XCTestCase {

    func testCatalogReloadAndSourceRemovalPreserveOpenOwnersAndInput() async throws {
        let fixture = try HostedManagementFixture()
        defer { fixture.close() }
        let app = authoring(in: fixture, view: "window")
        defer { try? FileManager.default.removeItem(at: app.directory) }
        let source = try String(
            contentsOf: fixture.definition.folder.appendingPathComponent("init.luau"),
            encoding: .utf8
        )
        try app.write(source: source)
        await fixture.controller.shellAppCatalog.refresh()
        XCTAssertEqual(fixture.controller.commandHandler.performCommand(.shellAppOpen(app.id)), .executed)
        let runtime = try XCTUnwrap(fixture.manager.runtimes.values.first)
        await readyHosted(runtime)
        let package = runtime.package
        let input = try XCTUnwrap(runtime.surface.textInputs.values.first)
        let message = "State survives app discovery"
        try await applyHosted(message, to: runtime)
        let sourceView = runtime.surface.view
        let tokens = Set(fixture.manager.windows.keys)

        try app.write(
            manifest: app.manifest.replacingOccurrences(of: app.title, with: "New declaration"),
            source: source
        )
        await fixture.controller.shellAppCatalog.refresh()
        XCTAssertEqual(fixture.controller.shellAppCatalog.definitions[app.id]?.title, "New declaration")
        XCTAssertEqual(runtime.definition.title, app.title)
        XCTAssertTrue(runtime.package === package)
        XCTAssertTrue(runtime.surface.view === sourceView)
        XCTAssertTrue(runtime.surface.textInputs.values.contains { $0 === input })
        XCTAssertTrue(hostedSheetLabels(runtime.surface).contains(message))
        XCTAssertEqual(Set(fixture.manager.windows.keys), tokens)

        try FileManager.default.removeItem(at: app.folder)
        await fixture.controller.shellAppCatalog.refresh()
        XCTAssertNil(fixture.controller.shellAppCatalog.definitions[app.id])
        XCTAssertFalse(runtime.closed)
        XCTAssertEqual(Set(fixture.manager.windows.keys), tokens)
        XCTAssertEqual(fixture.controller.commandHandler.performCommand(.shellAppNewWindow(app.id)), .notFound)
        XCTAssertTrue(hostedSheetLabels(runtime.surface).contains(message))
        fixture.close()
        await ShellWidgetHost.flushRetiredWork()
    }

    private func authoring(in fixture: HostedManagementFixture, view: String = "main") -> ShellAppAuthoringFixture {
        ShellAppAuthoringFixture(
            config: fixture.controller.settings.settingsFileURL.deletingLastPathComponent(), view: view
        )
    }
}
