// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class ViewportGestureTests: XCTestCase {
    private func columns(_ widths: [CGFloat]) -> [NiriContainer] {
        widths.map { width in
            let column = NiriContainer()
            column.cachedWidth = width
            return column
        }
    }

    private func portraitColumns(_ heights: [CGFloat]) -> [NiriContainer] {
        heights.map { height in
            let column = NiriContainer()
            column.cachedWidth = 700
            column.cachedHeight = height
            return column
        }
    }

    private func makeState(activeColumnIndex: Int = 0, viewOffset: CGFloat = 0) -> ViewportState {
        var state = ViewportState()
        state.activeColumnIndex = activeColumnIndex
        state.viewOffset = viewOffset
        return state
    }

    func testPortraitDragSettlesUsingContainerHeights() {
        var state = makeState()
        state.endGesture(
            currentOffset: 65,
            release: .init(velocity: 0, duration: 1),
            columns: portraitColumns([100, 100, 100]),
            geometry: NiriViewportGeometry(
                gap: 10,
                viewportSpan: 150,
                orientation: .vertical
            ),
            motion: .disabled
        )

        XCTAssertEqual(state.activeColumnIndex, 1)
        XCTAssertEqual(state.viewOffset, -40)
        XCTAssertEqual(state.offsetTransition.kind, .jump)
    }
}
