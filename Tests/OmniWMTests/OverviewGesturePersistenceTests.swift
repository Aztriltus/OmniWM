// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

final class OverviewGesturePersistenceTests: XCTestCase {
    @MainActor
    func testAbsentOverviewKeysUseDefaultsWithoutEnumeratingMonitors() throws {
        let fixture = try makeFixture()
        defer { fixture.remove() }
        let data = Data("return { gestures = {} }".utf8)
        try data.write(to: fixture.fileURL)
        var monitorCalls = 0
        let persistence = SettingsFilePersistence(
            directory: fixture.directory,
            startWatching: false,
            deferSaves: false,
            monitorProvider: {
                monitorCalls += 1
                return []
            }
        )

        let outcome = persistence.loadOutcome()
        let export = try XCTUnwrap(outcome.export)

        XCTAssertEqual(export.gestures.overviewGestureEnabled, false)
        XCTAssertEqual(export.gestures.overviewGestureFingerCount, .four)
        XCTAssertNil(outcome.notice)
        XCTAssertEqual(monitorCalls, 0)
        XCTAssertEqual(try Data(contentsOf: fixture.fileURL), data)
        XCTAssertEqual(try SettingsLuauFixture.decode(SettingsLuauDocument.initialSource(export)), export)
    }

    func testMalformedOverviewTypesAndFingerCountsRejectDecode() throws {
        for (key, replacement) in [
            ("overviewGestureEnabled", "\"true\""),
            ("overviewGestureEnabled", "1"),
            ("overviewGestureFingerCount", "\"four\""),
            ("overviewGestureFingerCount", "true"),
            ("overviewGestureFingerCount", "2"),
            ("overviewGestureFingerCount", "5")
        ] {
            let data = try canonicalData(replacing: [key: replacement])
            XCTAssertThrowsError(try SettingsLuauFixture.decode(data), "\(key) = \(replacement)")
        }
    }

    private struct Fixture {
        let root: URL
        let directory: URL

        var fileURL: URL {
            directory.appendingPathComponent(SettingsFilePersistence.fileName)
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMOverviewGesturePersistenceTests-\(UUID().uuidString)", isDirectory: true)
        let directory = root.appendingPathComponent("config", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return Fixture(root: root, directory: directory)
    }

    @MainActor
    private func makePersistence(in fixture: Fixture, monitors: [Monitor]) -> SettingsFilePersistence {
        SettingsFilePersistence(
            directory: fixture.directory,
            startWatching: false,
            deferSaves: false,
            monitorProvider: { monitors }
        )
    }

    private func makeMonitor(vertical: Bool) -> Monitor {
        let frame = CGRect(x: 0, y: 0, width: vertical ? 900 : 1440, height: vertical ? 1440 : 900)
        return Monitor(
            id: .init(displayId: 42),
            displayId: 42,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Gesture Test Monitor"
        )
    }

    private func canonicalData(
        removing keys: Set<String> = [],
        replacing replacements: [String: String] = [:]
    ) throws -> Data {
        let canonical = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let lines = canonical.components(separatedBy: "\n").compactMap { line -> String? in
            guard let key = line.trimmingCharacters(in: .whitespaces).components(separatedBy: " = ").first
            else { return line }
            if keys.contains(key) { return nil }
            if let replacement = replacements[key] { return "\(key) = \(replacement)," }
            return line
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func assertRejected(
        _ notice: SettingsConfigNotice?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let notice, case let .invalidRejected(reason) = notice else {
            return XCTFail("Expected conflicting gestures to reject the settings file", file: file, line: line)
        }
        XCTAssertFalse(reason.isEmpty, file: file, line: line)
    }
}
