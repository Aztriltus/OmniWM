// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriPortraitRevealIntegrationTests: XCTestCase {
    func testTransitionToColumnUsesTheConfiguredPrimaryAxis() {
        let columns = (0 ..< 3).map { _ in NiriContainer() }
        for column in columns {
            column.cachedWidth = 400
            column.cachedHeight = 600
        }

        let workspaceId = WorkspaceDescriptor.ID()
        let scenarios: [(orientation: Monitor.Orientation, frame: CGRect, expectedOffset: CGFloat)] = [
            (.horizontal, CGRect(x: 0, y: 0, width: 1_000, height: 800), -600),
            (.vertical, CGRect(x: 0, y: 0, width: 1_000, height: 800), -200)
        ]

        for scenario in scenarios {
            var state = ViewportState()
            state.transitionToColumn(
                2,
                columns: columns,
                context: NiriInteractionContext(
                    workspaceId: workspaceId,
                    motion: .disabled,
                    workingFrame: scenario.frame,
                    gaps: 0,
                    orientation: scenario.orientation
                ),
                animate: false,
                scale: 1,
                viewFrame: scenario.frame
            )

            XCTAssertEqual(state.activeColumnIndex, 2)
            XCTAssertEqual(state.viewOffset, scenario.expectedOffset)
        }
    }
}
