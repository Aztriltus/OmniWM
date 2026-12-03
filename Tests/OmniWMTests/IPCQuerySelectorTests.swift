// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMIPC
import XCTest

final class IPCQuerySelectorTests: XCTestCase {

    func testSettingNilClearsOnlyValueSelector() throws {
        let original = IPCQuerySelectors(window: "window", workspace: "workspace", bundleId: "bundle")
        let updated = original.setting(.workspace)

        XCTAssertEqual(try fields(updated) as NSDictionary, ["window": "window", "bundleId": "bundle"] as NSDictionary)
        XCTAssertEqual(updated.providedSelectorNames, [.window, .bundleId])
        XCTAssertEqual(original.workspace, "workspace")
    }

    private func fields(_ selectors: IPCQuerySelectors) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(selectors)) as? [String: Any])
    }
}
