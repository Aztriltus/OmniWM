// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class OverviewSettingsLuauTests: XCTestCase {
    func testDefaultsMatchOverviewContract() {
        let defaults = SettingsExport.defaults()

        XCTAssertEqual(defaults.overview.enabled, true)
        XCTAssertEqual(defaults.overview.zoom, 1.0)
        XCTAssertEqual(defaults.overview.invertScrollDirection, false)
        XCTAssertEqual(defaults.overview.mouseScrollSpeed, 1)
        XCTAssertNil(defaults.overview.mouseButton)
        XCTAssertEqual(defaults.overview.backdrop, color(0.05, 0.05, 0.08, 0))
    }

    func testRoundTripsCanonicalOverviewTables() throws {
        var export = SettingsExport.defaults()
        export.overview.enabled = false
        export.overview.zoom = 1.25
        export.overview.invertScrollDirection = true
        export.overview.mouseScrollSpeed = 1.75
        export.overview.mouseButton = 4
        export.overview.backdrop = color(0.1, 0.2, 0.3, 0.4)

        let data = try SettingsLuauDocument.initialSource(export)
        let fields = try SettingsLuauFixture.fields(in: data)
        let decoded = try SettingsLuauFixture.decode(data)

        XCTAssertNotNil(fields["overview"])
        XCTAssertEqual(fields["overview"]?["enabled"], .boolean(false))
        XCTAssertNotNil(fields["overview"]?["backdrop"])
        XCTAssertEqual(decoded.overview.zoom, export.overview.zoom)
        XCTAssertEqual(decoded.overview.enabled, false)
        XCTAssertEqual(decoded.overview.invertScrollDirection, true)
        XCTAssertEqual(decoded.overview.mouseScrollSpeed, 1.75)
        XCTAssertEqual(decoded.overview.mouseButton, 4)
        XCTAssertEqual(decoded.overview.backdrop, export.overview.backdrop)
    }

    func testMissingEnabledDefaultsToOn() throws {
        var export = SettingsExport.defaults()
        export.overview.enabled = nil
        let source = String(decoding: try SettingsLuauDocument.initialSource(export), as: UTF8.self)
        XCTAssertEqual(try SettingsLuauFixture.decode(Data(source.utf8)).overview.enabled, true)
    }

    func testMalformedOverviewTypesRejectDecode() throws {
        for (path, value) in [
            (["overview", "zoom"], SettingsLuauValue.string("large")),
            (["overview", "backdrop", "red"], .string("dark")),
        ] {
            var tree = try SettingsLuauValue.fields(of: .defaults())
            tree.set(value, at: path[...])
            XCTAssertThrowsError(try SettingsLuauDocument(Data(("return " + tree.literal()).utf8))) { error in
                XCTAssertTrue(
                    error.localizedDescription.contains(path.joined(separator: ".")),
                    error.localizedDescription
                )
            }
        }
    }


    @MainActor
    func testApplyExportClampsFiniteZoomBoundsAndExportsNormalizedValues() {
        let settings = makeSettingsStore()
        var export = SettingsExport.defaults()

        export.overview.zoom = 0.25
        settings.applyExport(export)
        XCTAssertEqual(settings.overview.zoom, 0.5)

        export.overview.zoom = 2
        settings.applyExport(export)
        XCTAssertEqual(settings.overview.zoom, 1.5)
        XCTAssertEqual(settings.toExport().overview.zoom, 1.5)
    }

    @MainActor
    func testAutosavePersistsEveryOverviewSetting() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMOverviewAutosaveTests-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }
        let persistence = SettingsFilePersistence(
            directory: root.appendingPathComponent("config", isDirectory: true),
            startWatching: false,
            deferSaves: false
        )
        let settings = SettingsStore(
            persistence: persistence,
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: true
        )

        settings.overview.zoom = 1.25
        settings.overview.invertScrollDirection = true
        settings.overview.mouseScrollSpeed = 0.05
        try settings.setOverviewMouseButton(2)
        settings.overview.backdropColor = color(0.1, 0.2, 0.3, 0.4)

        let persisted = try SettingsLuauDocument(Data(contentsOf: persistence.fileURL)).export
        XCTAssertEqual(persisted.overview.zoom, settings.overview.zoom)
        XCTAssertEqual(persisted.overview.invertScrollDirection, true)
        XCTAssertEqual(persisted.overview.mouseScrollSpeed, 0.05)
        XCTAssertEqual(persisted.overview.mouseButton, 2)
        XCTAssertEqual(persisted.overview.backdrop, settings.overview.backdropColor)
    }

    @MainActor
    func testWheelSpeedLoadsWithinSupportedRange() {
        let settings = makeSettingsStore()
        for (value, expected) in [(0.0, 0.05), (0.05, 0.05), (2.0, 2.0), (3.0, 2.0), (.nan, 1.0)] {
            var export = SettingsExport.defaults()
            export.overview.mouseScrollSpeed = value
            settings.applyExport(export)
            XCTAssertEqual(settings.overview.mouseScrollSpeed, expected)
            XCTAssertEqual(settings.toExport().overview.mouseScrollSpeed, expected)
        }
    }

    private func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> SettingsColor {
        SettingsColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    @MainActor
    private func makeSettingsStore() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMOverviewSettingsTests-\(UUID().uuidString)", isDirectory: true)
        return SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
    }
}
