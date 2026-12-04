// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class OverviewReusePoolTests: XCTestCase {
    func testTheLastCardReturnedIsTheFirstReused() {
        var pool = OverviewReusePool<Int>(capacity: 4)
        XCTAssertNil(pool.take())
        pool.put(1)
        pool.put(2)
        XCTAssertEqual(pool.take(), 2)
        XCTAssertEqual(pool.take(), 1)
        XCTAssertNil(pool.take())
    }

    func testAFullPoolRefusesMoreAndKeepsWhatItHas() {
        var pool = OverviewReusePool<Int>(capacity: 2)
        XCTAssertTrue(pool.put(1))
        XCTAssertTrue(pool.put(2))
        XCTAssertFalse(pool.put(3))
        XCTAssertEqual(pool.count, 2)
        XCTAssertEqual(pool.take(), 2)
    }

    func testPrewarmingBuildsOnlyTheShortfallAndNeverPastTheCapacity() {
        var pool = OverviewReusePool<Int>(capacity: 5)
        XCTAssertEqual(pool.shortfall(for: 3), 3)
        pool.put(1)
        pool.put(2)
        XCTAssertEqual(pool.shortfall(for: 3), 1)
        XCTAssertEqual(pool.shortfall(for: 12), 3)
        XCTAssertEqual(pool.shortfall(for: 1), 0)
        XCTAssertEqual(OverviewReusePool<Int>(capacity: -1).shortfall(for: 4), 0)
    }
}
