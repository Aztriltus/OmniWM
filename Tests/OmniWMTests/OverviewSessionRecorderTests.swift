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
        var stats = OverviewSessionStats()
        stats.reset(windowCount: 12, displaySize: CGSize(width: 3_840, height: 2_160), refreshRate: 120)
        for gap in [8.0, 8.5, 9.0] { stats.record(gap: gap, closing: false) }
        stats.record(gap: 25.0, closing: true)
        stats.solves.append(0.4)
        stats.solves.append(1.2)
        stats.firstSharpMilliseconds = 37.6
        stats.displayCrops = 3
        stats.stillsMilliseconds = 41.4
        stats.streamsAfterTransition = 9
        stats.streamsDuringTransition = 1
        XCTAssertEqual(
            OverviewSessionRecorder.line(&stats),
            "overview windows=12 display=3840x2160@120 frames=4 p50=8.5ms p95=25.0ms max=25.0ms over=1"
                + " budget=8.3ms open_p95=9.0ms open_max=9.0ms close_p95=25.0ms close_max=25.0ms"
                + " stalls=1 stall_ms=25ms first_sharp=38ms crops=3 crop_skip=- crop_reject=- stills=41ms streams_during=1 streams_after=9"
                + " solves=2 solve_p50=0.4ms solve_max=1.2ms stall_top=- main_ms=0ms unattributed_ms=0ms"
                + " late_p95=- late_max=- stall_samples=0 held_events=0 held_subscriptions=0"
        )
    }

    @MainActor
    func testEmptySessionLogsDashes() {
        var stats = OverviewSessionStats()
        stats.reset(windowCount: 0, displaySize: .zero, refreshRate: 60)
        XCTAssertEqual(
            OverviewSessionRecorder.line(&stats),
            "overview windows=0 display=0x0@60 frames=0 p50=- p95=- max=- over=0 budget=16.7ms"
                + " open_p95=- open_max=- close_p95=- close_max=- stalls=0 stall_ms=0ms first_sharp=- crops=0"
                + " crop_skip=- crop_reject=- stills=- streams_during=0 streams_after=0 solves=0 solve_p50=- solve_max=-"
                + " stall_top=- main_ms=0ms unattributed_ms=0ms late_p95=- late_max=- stall_samples=0 held_events=0 held_subscriptions=0"
        )
    }

    /// A stall is a frame longer than two refreshes; one just under the line is a slow frame, not a stall.
    func testStallsCountFramesOverTwiceTheBudgetAndSumTheirLength() {
        var stats = OverviewSessionStats()
        stats.reset(windowCount: 1, displaySize: .zero, refreshRate: 120)
        for gap in [8.3, 16.6, 16.7, 38.9, 75.1] { stats.record(gap: gap, closing: false) }
        XCTAssertEqual(stats.stallCount, 3)
        XCTAssertEqual(stats.stallMilliseconds, 16.7 + 38.9 + 75.1, accuracy: 1e-9)
    }

    func testOpenAndCloseFramesAreKeptApartAndBothCountInTheTotal() {
        var stats = OverviewSessionStats()
        stats.reset(windowCount: 1, displaySize: .zero, refreshRate: 60)
        stats.record(gap: 16.7, closing: false)
        stats.record(gap: 17.0, closing: false)
        stats.record(gap: 40.0, closing: true)
        XCTAssertEqual(stats.frames.count, 3)
        XCTAssertEqual(stats.openFrames.maximum, 17.0)
        XCTAssertEqual(stats.closeFrames.maximum, 40.0)
        XCTAssertEqual(stats.closeFrames.count, 1)
    }

    func testResetClearsTheLastSession() {
        var stats = OverviewSessionStats()
        stats.reset(windowCount: 1, displaySize: .zero, refreshRate: 60)
        stats.record(gap: 50, closing: true)
        stats.firstSharpMilliseconds = 10
        stats.streamsDuringTransition = 2
        stats.reset(windowCount: 2, displaySize: .zero, refreshRate: 60)
        XCTAssertEqual(stats.frames.count, 0)
        XCTAssertEqual(stats.closeFrames.count, 0)
        XCTAssertEqual(stats.stallCount, 0)
        XCTAssertNil(stats.firstSharpMilliseconds)
        XCTAssertEqual(stats.streamsDuringTransition, 0)
    }

    @MainActor
    func testRecorderTimesTheFirstSharpPictureFromTheGestureAndKeepsOnlyTheFirst() {
        var logged: [String] = []
        let recorder = OverviewSessionRecorder { logged.append($0) }
        recorder.begin(windowCount: 2, displaySize: CGSize(width: 3_024, height: 1_964), refreshRate: 120, at: 100)
        recorder.sharpContentAvailable(at: 100.042)
        recorder.sharpContentAvailable(at: 100.300)
        recorder.transitionChanged(active: true, closing: false)
        recorder.frame(at: 100.0)
        recorder.frame(at: 100.0083)
        recorder.transitionChanged(active: true, closing: true)
        recorder.frame(at: 100.0166)
        recorder.frame(at: 100.05)
        recorder.streamStarted(duringTransition: false)
        recorder.end()
        let line = recorder.lastLine ?? ""
        XCTAssertTrue(line.contains(" display=3024x1964@120 "), line)
        XCTAssertTrue(line.contains(" first_sharp=42ms "), line)
        XCTAssertTrue(line.contains(" frames=2 "), line)
        XCTAssertTrue(line.contains(" close_max=33.4ms "), line)
        XCTAssertTrue(line.contains(" stalls=1 stall_ms=33ms "), line)
        XCTAssertTrue(line.contains(" streams_during=0 streams_after=1 "), line)
        // The line goes to the sink it was given, never to the app's log, so a test cannot pass for a session.
        XCTAssertEqual(logged, [line])
    }

    /// A whole open (finger-tracked, then the spring) and close is measured end to end; ticks while Overview rests
    /// open, or after it has closed, are not transition frames.
    @MainActor
    func testFramesAreCountedAcrossAWholeOpenAndClose() {
        var logged: [String] = []
        let recorder = OverviewSessionRecorder { logged.append($0) }
        let budget = 1.0 / 120
        recorder.begin(windowCount: 10, displaySize: CGSize(width: 3_456, height: 2_234), refreshRate: 120, at: 0)
        var time = 0.0
        func tick(_ count: Int) {
            for _ in 0 ..< count {
                recorder.frame(at: time)
                time += budget
            }
        }
        recorder.transitionChanged(active: true, closing: false)
        tick(50)
        recorder.transitionChanged(active: false, closing: false)
        tick(200)
        recorder.transitionChanged(active: true, closing: true)
        tick(40)
        recorder.transitionChanged(active: false, closing: false)
        tick(10)
        recorder.end()
        let line = recorder.lastLine ?? ""
        XCTAssertTrue(line.contains(" display=3456x2234@120 "), line)
        XCTAssertTrue(line.contains(" frames=88 "), line)
        XCTAssertTrue(line.contains(" stalls=0 "), line)
        XCTAssertTrue(line.contains(" open_max=8.3ms "), line)
        XCTAssertTrue(line.contains(" close_max=8.3ms "), line)
        XCTAssertEqual(logged.count, 1)
    }

    /// A stalled frame is put down to the sections that ran inside it; the line names the worst three, the total
    /// section time inside the transition, and the part of the stall beyond its own frame that no section covers.
    @MainActor
    func testStalledFramesAreAttributedToTheSectionsInsideThem() {
        let clock = OverviewTestClock(now: 100)
        let profiler = OverviewMainThreadProfiler { clock.now }
        profiler.begin(observesCommits: false)
        let recorder = OverviewSessionRecorder(sink: { _ in }, profiler: profiler)
        recorder.begin(windowCount: 4, displaySize: .zero, refreshRate: 120, at: 100)
        recorder.transitionChanged(active: true, closing: false)
        recorder.frame(at: 100.0)
        recorder.frame(at: 100.0083)
        // 25 ms of frame updates, then a 2 ms picture, inside one 50 ms gap.
        profiler.record(.frameUpdate, start: 100.010, end: 100.035)
        profiler.record(.picture, start: 100.036, end: 100.038)
        // A section that ended before the gap began is not part of it.
        profiler.record(.snapshot, start: 99.990, end: 99.999)
        recorder.frame(at: 100.0583)
        recorder.frame(at: 100.0666)
        clock.now = 100.07
        recorder.end()
        let line = recorder.lastLine ?? ""
        XCTAssertTrue(line.contains(" stalls=1 stall_ms=50ms "), line)
        XCTAssertTrue(line.contains(" stall_top=frame_update:25ms,picture:2ms main_ms="), line)
        // Recorded inside the transition: 25 + 2 + 9 (the earlier snapshot), and the recorder's own ticks.
        XCTAssertTrue(line.contains(" main_ms=36ms "), line)
        // 50 ms gap - 8.3 ms frame - 27 ms covered = 14.7 ms nobody's.
        XCTAssertTrue(line.contains(" unattributed_ms=15ms late_p95=- "), line)
        XCTAssertFalse(profiler.isActive)
    }

    @MainActor
    func testTheFirstReasonCropsWereSkippedIsLoggedAndAnyCropClearsIt() {
        let recorder = OverviewSessionRecorder { _ in }
        recorder.begin(windowCount: 3, displaySize: .zero, refreshRate: 60, at: 0)
        recorder.displayCropsSkipped(.stripMoving)
        recorder.displayCropsSkipped(.captureFailed)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" crops=0 crop_skip=strip_moving ") == true)
        recorder.begin(windowCount: 3, displaySize: .zero, refreshRate: 60, at: 0)
        recorder.displayCrops(3)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" crops=3 crop_skip=- ") == true)
    }

    /// When no window was cut because every on-screen one was turned down, the reason carries the counts; when some
    /// were cut, the counts of the rest still show.
    @MainActor
    func testCropRejectionsAreCountedOnTheLine() {
        let recorder = OverviewSessionRecorder { _ in }
        recorder.begin(windowCount: 9, displaySize: .zero, refreshRate: 60, at: 0)
        recorder.displayCropRejections("off:2,unlisted:3,tab:1,overlap:5")
        recorder.displayCropsSkipped(.noEligibleWindow)
        recorder.end()
        XCTAssertTrue(
            recorder.lastLine?.contains(
                " crops=0 crop_skip=no_eligible_window(off:2,unlisted:3,tab:1,overlap:5) crop_reject=off:2,unlisted:3,tab:1,overlap:5 "
            ) == true,
            recorder.lastLine ?? ""
        )
        recorder.begin(windowCount: 9, displaySize: .zero, refreshRate: 60, at: 0)
        recorder.displayCropRejections("off:1")
        recorder.displayCrops(2)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" crops=2 crop_skip=- crop_reject=off:1 ") == true)
        recorder.begin(windowCount: 9, displaySize: .zero, refreshRate: 60, at: 0)
        recorder.displayCropsSkipped(.stripMoving)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" crop_skip=strip_moving crop_reject=- ") == true)
    }
}

/// A clock the test moves by hand.
@MainActor
final class OverviewTestClock {
    var now: Double

    init(now: Double) {
        self.now = now
    }
}
