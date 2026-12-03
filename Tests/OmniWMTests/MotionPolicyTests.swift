// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class MotionPolicyTests: XCTestCase {
    func testSpeedObserversNormalizeWithoutReenteringForValidValues() {
        let policy = MotionPolicy(animationSpeed: 2)
        XCTAssertEqual(policy.snapshot().animationSpeed, 2)
        for (value, expected) in [(Double.nan, 1.0), (.infinity, 1), (0, 0.25), (10, 4), (2, 2)] {
            policy.animationSpeed = value
            XCTAssertEqual(policy.animationSpeed, expected)
            XCTAssertEqual(policy.snapshot().animationSpeed, expected)
        }
    }

    func testSystemReduceMotionMasksUserToggleWithoutOverwritingIt() {
        let policy = MotionPolicy(animationsEnabled: true)
        XCTAssertTrue(policy.animationsEnabled)

        policy.systemReducesMotion = true
        XCTAssertFalse(policy.animationsEnabled)
        XCTAssertTrue(policy.userAnimationsEnabled)
        XCTAssertEqual(policy.snapshot(), .disabled)

        policy.animationsEnabled = false
        XCTAssertFalse(policy.userAnimationsEnabled)
        policy.animationsEnabled = true
        XCTAssertTrue(policy.userAnimationsEnabled)
        XCTAssertFalse(policy.animationsEnabled)

        policy.systemReducesMotion = false
        XCTAssertTrue(policy.animationsEnabled)
        XCTAssertEqual(policy.snapshot(), .enabled)
    }

}
