// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class OverviewStallAttributionTests: XCTestCase {
    private let budget = 1.0 / 120

    // MARK: The ring

    func testTheRingKeepsTheNewestEntriesOldestFirstWithoutGrowing() {
        var log = OverviewSectionLog(capacity: 3)
        for index in 0 ..< 5 {
            log.append(.frameUpdate, start: Double(index), end: Double(index) + 0.5)
        }
        var starts: [Double] = []
        log.forEach { starts.append($0.start) }
        XCTAssertEqual(starts, [2, 3, 4])
        XCTAssertEqual(log.count, 3)
        XCTAssertEqual(log.capacity, 3)
        log.removeAll()
        var none = 0
        log.forEach { _ in none += 1 }
        XCTAssertEqual(none, 0)
    }

    func testAnEndBeforeTheStartIsKeptAsAnEmptySection() {
        var log = OverviewSectionLog(capacity: 2)
        log.append(.picture, start: 5, end: 4)
        log.forEach { XCTAssertEqual($0.end, 5) }
    }

    // MARK: Overlap sums

    func testOnlyTheOverlapWithTheStallCounts() {
        var log = OverviewSectionLog(capacity: 8)
        log.append(.frameUpdate, start: 0.990, end: 1.010)   // 10 ms inside
        log.append(.picture, start: 1.020, end: 1.030)       // 10 ms inside
        log.append(.snapshot, start: 1.045, end: 1.100)      // 5 ms inside
        log.append(.wallpaper, start: 0.5, end: 0.6)         // before
        log.append(.stripTick, start: 1.2, end: 1.3)         // after
        var attribution = OverviewStallAttribution(logCapacity: 8)
        attribution.attribute(start: 1.0, end: 1.050, budget: budget, log: log)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.frameUpdate.rawValue], 10, accuracy: 1e-6)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.picture.rawValue], 10, accuracy: 1e-6)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.snapshot.rawValue], 5, accuracy: 1e-6)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.wallpaper.rawValue], 0)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.stripTick.rawValue], 0)
        // 50 ms - 8.33 ms frame - 25 ms covered.
        XCTAssertEqual(attribution.unattributedMilliseconds, 50 - budget * 1000 - 25, accuracy: 1e-6)
    }

    /// A section inside another counts for both labels, but its time is covered once.
    func testNestedSectionsCountForEachLabelButCoverTheStallOnce() {
        var log = OverviewSectionLog(capacity: 8)
        log.append(.caCommit, start: 2.000, end: 2.030)
        log.append(.frameUpdate, start: 2.005, end: 2.025)
        var attribution = OverviewStallAttribution(logCapacity: 8)
        attribution.attribute(start: 2.0, end: 2.040, budget: budget, log: log)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.caCommit.rawValue], 30, accuracy: 1e-6)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.frameUpdate.rawValue], 20, accuracy: 1e-6)
        XCTAssertEqual(attribution.unattributedMilliseconds, 40 - budget * 1000 - 30, accuracy: 1e-6)
    }

    func testAStallFullyCoveredLeavesNothingUnattributed() {
        var log = OverviewSectionLog(capacity: 4)
        log.append(.stripTick, start: 0.9, end: 1.1)
        var attribution = OverviewStallAttribution(logCapacity: 4)
        attribution.attribute(start: 1.0, end: 1.025, budget: budget, log: log)
        XCTAssertEqual(attribution.unattributedMilliseconds, 0)
        XCTAssertEqual(attribution.milliseconds[OverviewSection.stripTick.rawValue], 25, accuracy: 1e-6)
    }

    func testAStallWithNoSectionIsUnattributedBeyondItsOwnFrame() {
        let log = OverviewSectionLog(capacity: 4)
        var attribution = OverviewStallAttribution(logCapacity: 4)
        attribution.attribute(start: 1.0, end: 1.030, budget: budget, log: log)
        attribution.attribute(start: 2.0, end: 2.020, budget: budget, log: log)
        XCTAssertEqual(attribution.unattributedMilliseconds, 50 - 2 * budget * 1000, accuracy: 1e-6)
        XCTAssertEqual(attribution.topField(), "-")
    }

    func testDisjointAndTouchingIntervalsUnionCorrectly() {
        var intervals: [(start: Double, end: Double)] = [(5, 6), (1, 2), (2, 3), (2.5, 4), (10, 10)]
        XCTAssertEqual(OverviewStallAttribution.unionLength(&intervals, count: 5), 4, accuracy: 1e-12)
        var single: [(start: Double, end: Double)] = [(1, 3)]
        XCTAssertEqual(OverviewStallAttribution.unionLength(&single, count: 1), 2, accuracy: 1e-12)
        XCTAssertEqual(OverviewStallAttribution.unionLength(&single, count: 0), 0)
    }

    // MARK: Top three

    func testTheTopThreeAreTheLargestMostFirstWithTiesInLabelOrder() {
        var log = OverviewSectionLog(capacity: 8)
        log.append(.picture, start: 0.000, end: 0.004)
        log.append(.frameUpdate, start: 0.010, end: 0.040)
        log.append(.snapshot, start: 0.000, end: 0.004)
        log.append(.caCommit, start: 0.060, end: 0.072)
        log.append(.wallpaper, start: 0.080, end: 0.081)
        var attribution = OverviewStallAttribution(logCapacity: 8)
        attribution.attribute(start: 0, end: 0.1, budget: budget, log: log)
        XCTAssertEqual(attribution.top(3).map(\.section), [.frameUpdate, .caCommit, .snapshot])
        XCTAssertEqual(attribution.topField(), "frame_update:30ms,ca_commit:12ms,snapshot:4ms")
    }

    func testStallsAddUpAcrossTheSessionAndResetClearsThem() {
        var log = OverviewSectionLog(capacity: 8)
        log.append(.frameUpdate, start: 1.000, end: 1.020)
        log.append(.frameUpdate, start: 2.000, end: 2.020)
        var attribution = OverviewStallAttribution(logCapacity: 8)
        attribution.attribute(start: 0.995, end: 1.025, budget: budget, log: log)
        attribution.attribute(start: 1.995, end: 2.025, budget: budget, log: log)
        XCTAssertEqual(attribution.topField(), "frame_update:40ms")
        attribution.reset()
        XCTAssertEqual(attribution.topField(), "-")
        XCTAssertEqual(attribution.unattributedMilliseconds, 0)
    }

    // MARK: The profiler

    @MainActor
    func testNothingIsRecordedOutsideASessionAndOnlyOutermostSectionsCountTowardsMainTime() {
        let clock = OverviewTestClock(now: 0)
        let profiler = OverviewMainThreadProfiler { clock.now }
        profiler.measure(.snapshot) { clock.now += 0.010 }
        XCTAssertEqual(profiler.log.count, 0)

        profiler.begin(observesCommits: false)
        profiler.isInTransition = true
        profiler.measure(.layerUpdate) {
            clock.now += 0.002
            profiler.measure(.picture) { clock.now += 0.003 }
        }
        profiler.isInTransition = false
        profiler.measure(.wallpaper) { clock.now += 0.050 }
        XCTAssertEqual(profiler.log.count, 3)
        // 5 ms of layer update (the picture inside it is not added again); the wallpaper ran outside the transition.
        XCTAssertEqual(profiler.transitionMilliseconds, 5, accuracy: 1e-9)
        profiler.end()
        XCTAssertFalse(profiler.isActive)
        XCTAssertEqual(profiler.measure(.picture) { 7 }, 7)
    }
}
