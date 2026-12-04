// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Where the strip comes to rest when a three-finger swipe is released.
@MainActor
final class TrackpadStripSnapTests: XCTestCase {
    private let gap: CGFloat = 10
    private let viewportSpan: CGFloat = 300

    /// Columns exactly one screen wide, so every resting place is one column's own left edge.
    private func screenWideColumns(_ count: Int) -> [NiriContainer] {
        (0 ..< count).map { _ in
            let column = NiriContainer()
            column.cachedWidth = viewportSpan
            return column
        }
    }

    private func release(
        at currentOffset: Double,
        velocity: Double = 0,
        duration: TimeInterval = 1,
        activeColumn: Int = 0
    ) -> ViewportState {
        var state = ViewportState()
        state.activeColumnIndex = activeColumn
        state.endGesture(
            currentOffset: currentOffset,
            release: .init(velocity: velocity, duration: duration),
            columns: screenWideColumns(4),
            geometry: NiriViewportGeometry(gap: gap, viewportSpan: viewportSpan, orientation: .horizontal),
            motion: .disabled
        )
        return state
    }

    /// Where the left edge of the screen sits on the strip once the swipe has settled.
    private func screenStart(of state: ViewportState) -> CGFloat {
        CGFloat(state.activeColumnIndex) * (viewportSpan + gap) + state.viewOffset
    }

    func testReleasingADragBetweenTwoColumnsSettlesOnTheNearerColumn() {
        let nearerTheFirst = release(at: 140)
        let nearerTheSecond = release(at: 200)

        XCTAssertEqual(nearerTheFirst.activeColumnIndex, 0)
        XCTAssertEqual(screenStart(of: nearerTheFirst), 0, accuracy: 0.5)
        XCTAssertEqual(nearerTheSecond.activeColumnIndex, 1)
        XCTAssertEqual(screenStart(of: nearerTheSecond), 310, accuracy: 0.5)
    }

    func testADragAlwaysLeavesAColumnFlushWithTheScreenEdge() {
        for current in stride(from: -40.0, through: 1_100.0, by: 37.0) {
            let state = release(at: current)
            let start = screenStart(of: state)
            let distanceToAColumnEdge = [0.0, 310, 620, 930].map { abs(Double(start) - $0) }.min() ?? .infinity
            XCTAssertLessThan(distanceToAColumnEdge, 0.5, "released at \(current) rested at \(start)")
        }
    }

    func testALongDragCrossesAsManyColumnsAsTheFingersDid() {
        XCTAssertEqual(release(at: 640).activeColumnIndex, 2)
        XCTAssertEqual(release(at: 900).activeColumnIndex, 3)
    }

    func testAFlickMovesOneColumnHoweverHardItIs() {
        for velocity in [700.0, 3_000, 20_000] {
            let short = release(at: 50, velocity: velocity, duration: 0.2)
            let long = release(at: 2_000, velocity: velocity, duration: 0.2)
            XCTAssertEqual(short.activeColumnIndex, 1)
            XCTAssertEqual(long.activeColumnIndex, 1)
            XCTAssertEqual(screenStart(of: long), 310, accuracy: 0.5)
        }
    }

    func testAFlickBackToTheLeftMovesOneColumnBack() {
        let state = release(at: -400, velocity: -3_000, duration: 0.1, activeColumn: 2)

        XCTAssertEqual(state.activeColumnIndex, 1)
        XCTAssertEqual(screenStart(of: state), 310, accuracy: 0.5)
    }

    func testAFlickPastTheEndStaysOnTheLastColumn() {
        let state = release(at: 80, velocity: 5_000, duration: 0.1, activeColumn: 3)

        XCTAssertEqual(state.activeColumnIndex, 3)
        XCTAssertEqual(screenStart(of: state), 930, accuracy: 0.5)
    }

    func testAFlickPastTheStartStaysOnTheFirstColumn() {
        let state = release(at: -80, velocity: -5_000, duration: 0.1)

        XCTAssertEqual(state.activeColumnIndex, 0)
        XCTAssertEqual(screenStart(of: state), 0, accuracy: 0.5)
    }

    func testReleasingWithNoColumnsLeavesTheViewWhereItWas() {
        var state = ViewportState()
        state.endGesture(
            currentOffset: 42,
            release: .init(velocity: 3_000, duration: 0.1),
            columns: [],
            geometry: NiriViewportGeometry(gap: gap, viewportSpan: viewportSpan, orientation: .horizontal),
            motion: .disabled
        )

        XCTAssertEqual(state.viewOffset, 42)
    }
}
