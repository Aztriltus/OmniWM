// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class OverviewSessionRecorderTests: XCTestCase {
    func testNearestRankPercentiles() {
        var samples = OverviewSampleBuffer(capacity: 16)
        for value in [5.0, 1, 4, 2, 3, 10, 6, 9, 8, 7] { samples.append(value) }
        XCTAssertEqual(samples.percentile(50), 5)
        XCTAssertEqual(samples.percentile(95), 10)
        XCTAssertEqual(samples.percentile(90), 9)
        XCTAssertEqual(samples.percentile(10), 1)
        XCTAssertEqual(samples.percentile(0), 1)
        XCTAssertEqual(samples.maximum, 10)
    }

    func testOneSampleIsEveryPercentileAndNoneIsNil() {
        var samples = OverviewSampleBuffer(capacity: 4)
        XCTAssertNil(samples.percentile(50))
        XCTAssertNil(samples.maximum)
        samples.append(8.3)
        XCTAssertEqual(samples.percentile(50), 8.3)
        XCTAssertEqual(samples.percentile(95), 8.3)
    }

    func testFullBufferDropsInsteadOfGrowingAndIgnoresNonFiniteSamples() {
        var samples = OverviewSampleBuffer(capacity: 2)
        samples.append(1)
        samples.append(.nan)
        samples.append(2)
        samples.append(3)
        XCTAssertEqual(samples.count, 2)
        XCTAssertEqual(samples.dropped, 1)
        XCTAssertEqual(samples.maximum, 2)
    }

    func testCountsFramesOverBudget() {
        var samples = OverviewSampleBuffer(capacity: 8)
        for value in [8.3, 8.4, 10.3, 10.5, 16.7] { samples.append(value) }
        XCTAssertEqual(samples.count(over: 8.33 * 1.25), 2)
    }

    @MainActor
    func testLogLineFormat() {
        var frames = OverviewSampleBuffer(capacity: 8)
        for value in [8.0, 8.5, 9.0, 25.0] { frames.append(value) }
        var solves = OverviewSampleBuffer(capacity: 8)
        solves.append(0.4)
        solves.append(1.2)
        let line = OverviewSessionRecorder.line(
            windowCount: 12, displaySize: CGSize(width: 3_840, height: 2_160), refreshRate: 120,
            frames: &frames, solves: &solves, stillsMilliseconds: 41.4
        )
        XCTAssertEqual(
            line,
            "overview windows=12 display=3840x2160@120 frames=4 p50=8.5ms p95=25.0ms max=25.0ms over=1"
                + " budget=8.3ms solves=2 solve_p50=0.4ms solve_max=1.2ms stills=41ms"
        )
    }

    @MainActor
    func testEmptySessionLogsDashes() {
        var frames = OverviewSampleBuffer(capacity: 1)
        var solves = OverviewSampleBuffer(capacity: 1)
        let line = OverviewSessionRecorder.line(
            windowCount: 0, displaySize: .zero, refreshRate: 60,
            frames: &frames, solves: &solves, stillsMilliseconds: nil
        )
        XCTAssertEqual(
            line,
            "overview windows=0 display=0x0@60 frames=0 p50=- p95=- max=- over=0 budget=16.7ms solves=0"
                + " solve_p50=- solve_max=- stills=-"
        )
    }
}
