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
        projectedOffset: Double,
        currentOffset: Double = 0,
        snap: Bool,
        activeColumn: Int = 0
    ) -> ViewportState {
        var state = ViewportState()
        state.activeColumnIndex = activeColumn
        let columns = screenWideColumns(4)
        state.endGesture(
            currentOffset: currentOffset,
            projectedOffset: projectedOffset,
            columns: columns,
            geometry: NiriViewportGeometry(gap: gap, viewportSpan: viewportSpan, orientation: .horizontal),
            motion: .disabled,
            snapToColumn: snap
        )
        return state
    }

    /// Where the left edge of the screen sits on the strip once the swipe has settled.
    private func screenStart(of state: ViewportState) -> CGFloat {
        CGFloat(state.activeColumnIndex) * (viewportSpan + gap) + state.viewOffset
    }

    func testReleasingBetweenTwoColumnsSettlesOnTheNearerColumn() {
        let nearerTheFirst = release(projectedOffset: 140, snap: true)
        let nearerTheSecond = release(projectedOffset: 200, snap: true)

        XCTAssertEqual(nearerTheFirst.activeColumnIndex, 0)
        XCTAssertEqual(screenStart(of: nearerTheFirst), 0, accuracy: 0.5)
        XCTAssertEqual(nearerTheSecond.activeColumnIndex, 1)
        XCTAssertEqual(screenStart(of: nearerTheSecond), 310, accuracy: 0.5)
    }

    func testASnappedReleaseAlwaysLeavesAColumnFlushWithTheScreenEdge() {
        for projected in stride(from: -40.0, through: 700.0, by: 37.0) {
            let state = release(projectedOffset: projected, snap: true)
            let start = screenStart(of: state)
            let distanceToAColumnEdge = [0.0, 310, 620, 930].map { abs(Double(start) - $0) }.min() ?? .infinity
            XCTAssertLessThan(distanceToAColumnEdge, 0.5, "projected \(projected) rested at \(start)")
        }
    }

    func testAFlingFurtherRightSettlesOnALaterColumn() {
        let short = release(projectedOffset: 320, snap: true)
        let long = release(projectedOffset: 640, snap: true)

        XCTAssertEqual(short.activeColumnIndex, 1)
        XCTAssertEqual(long.activeColumnIndex, 2)
    }

    func testAFlingBackToTheLeftSettlesOnAnEarlierColumn() {
        let state = release(projectedOffset: -300, currentOffset: 0, snap: true, activeColumn: 2)

        XCTAssertEqual(state.activeColumnIndex, 1)
        XCTAssertEqual(screenStart(of: state), 310, accuracy: 0.5)
    }

    func testAFlingPastTheEndStopsOnTheLastColumn() {
        let state = release(projectedOffset: 5_000, snap: true)

        XCTAssertEqual(state.activeColumnIndex, 3)
        XCTAssertEqual(screenStart(of: state), 930, accuracy: 0.5)
    }

    func testAFlingPastTheStartStopsOnTheFirstColumn() {
        let state = release(projectedOffset: -5_000, snap: true)

        XCTAssertEqual(state.activeColumnIndex, 0)
        XCTAssertEqual(screenStart(of: state), 0, accuracy: 0.5)
    }

    func testWithSnappingOffTheStripRestsWhereTheFlingEndsInsteadOfOnAColumn() {
        let snapped = release(projectedOffset: 140, snap: true)
        let free = release(projectedOffset: 140, snap: false)

        XCTAssertEqual(screenStart(of: snapped), 0, accuracy: 0.5)
        XCTAssertEqual(screenStart(of: free), 140, accuracy: 0.5)
    }

    func testTheProductSnapsToColumns() {
        XCTAssertEqual(FixedSettings.trackpadScrollStyle, .snap)
    }

    func testReleasingWithNoColumnsLeavesTheViewWhereItWas() {
        var state = ViewportState()
        state.endGesture(
            currentOffset: 42,
            projectedOffset: 400,
            columns: [],
            geometry: NiriViewportGeometry(gap: gap, viewportSpan: viewportSpan, orientation: .horizontal),
            motion: .disabled,
            snapToColumn: true
        )

        XCTAssertEqual(state.viewOffset, 42)
    }
}
