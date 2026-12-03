// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class OverviewTransitionReleaseTests: XCTestCase {
    private func target(_ progress: Double, velocity: Double = 0, from start: Double) -> Double {
        OverviewNativeTransition.releaseTarget(progress: progress, velocity: velocity, startedAt: start)
    }

    func testOpeningCommitsPastAThirdAndSpringsBackBefore() {
        XCTAssertEqual(target(0.34, from: 0), 1)
        XCTAssertEqual(target(0.32, from: 0), 0)
        XCTAssertEqual(target(0.9, from: 0), 1)
    }

    func testClosingCommitsPastAThirdOfTheWayDown() {
        XCTAssertEqual(target(0.65, from: 1), 0)
        XCTAssertEqual(target(0.68, from: 1), 1)
        XCTAssertEqual(target(0.1, from: 1), 0)
    }

    func testMomentumCarriesASlowReleaseOverTheLine() {
        // 0.25 + 0.4 × 0.15 = 0.31 stays; 0.25 + 0.49 × 0.15 ≈ 0.32 stays; a faster push crosses.
        XCTAssertEqual(target(0.25, velocity: 0.4, from: 0), 0)
        XCTAssertEqual(target(0.30, velocity: 0.4, from: 0), 1)
        // Moving back towards the start while past the line springs back.
        XCTAssertEqual(target(0.40, velocity: -0.49, from: 0), 0)
    }

    func testAFlickDecidesByDirectionAlone() {
        XCTAssertEqual(target(0.05, velocity: 0.6, from: 0), 1)
        XCTAssertEqual(target(0.95, velocity: -0.6, from: 1), 0)
        XCTAssertEqual(target(0.95, velocity: -0.6, from: 0), 0)
    }

    func testOvershootSettlesAtTheEdgeItPassed() {
        XCTAssertEqual(target(1.05, velocity: -0.4, from: 0), 1)
        XCTAssertEqual(target(-0.05, velocity: 0.4, from: 1), 0)
    }
}
