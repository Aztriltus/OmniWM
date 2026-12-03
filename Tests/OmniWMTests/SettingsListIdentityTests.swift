// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class SettingsListIdentityTests: XCTestCase {

    func testNativeIDsMatchReorderedAndEditedRowsAndNeverClaimNewKeys() {
        let original = SettingsLuauValue.record(["id": .string("undo"), "binding": .string("Control+Z")])
        let changed = SettingsLuauValue.record(["id": .string("undo"), "binding": .string("Option+Z")])
        let inserted = SettingsLuauValue.record(["id": .string("redo"), "binding": .string("Option+Y")])
        XCTAssertEqual(
            SettingsListIdentity.match(path: ["hotkeys"], old: [original], new: [inserted, changed]),
            [nil, 0]
        )

        let path = ["routing", "arrangements", "0", "monitors"]
        let uuid = UUID().uuidString
        let monitor = SettingsLuauValue.record(["monitorDisplayUUID": .string(uuid), "monitorName": .string("Desk")])
        let renamed = SettingsLuauValue.record([
            "monitorDisplayUUID": .string(uuid.lowercased()),
            "monitorName": .string("Office")
        ])
        XCTAssertEqual(SettingsListIdentity.match(path: path, old: [monitor], new: [renamed]), [0])
    }
}
