// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class LayoutFrameReadPolicyTests: XCTestCase {
    private let known = CGRect(x: -1147, y: 40, width: 1148, height: 1076)
    private let fromWindowServer = CGRect(x: 583, y: 40, width: 1148, height: 1076)

    func testDuringATransitionTheKnownFrameIsUsedAndTheWindowServerIsNotAsked() {
        var asked = 0
        let frame = LayoutFrameReadPolicy(duringTransition: true).frame(known: known) {
            asked += 1
            return fromWindowServer
        }
        XCTAssertEqual(frame, known)
        XCTAssertEqual(asked, 0, "no window-server round trip while Overview zooms")
    }

    func testDuringATransitionAWindowWithNoKnownFrameIsStillAskedAbout() {
        var asked = 0
        let frame = LayoutFrameReadPolicy(duringTransition: true).frame(known: nil) {
            asked += 1
            return fromWindowServer
        }
        XCTAssertEqual(frame, fromWindowServer)
        XCTAssertEqual(asked, 1)
    }

    func testOutsideATransitionTheWindowServerIsAskedEvenWithAKnownFrame() {
        var asked = 0
        let frame = LayoutFrameReadPolicy(duringTransition: false).frame(known: known) {
            asked += 1
            return fromWindowServer
        }
        XCTAssertEqual(frame, fromWindowServer)
        XCTAssertEqual(asked, 1)
    }

    func testATransitionTrustsKnownFramesSoTheBatchedQuerySkipsThem() {
        let transition = LayoutFrameReadPolicy(duringTransition: true)
        XCTAssertTrue(transition.trustsKnownFrames(requested: false))
        XCTAssertTrue(transition.trustsKnownFrames(requested: true))
    }

    func testOutsideATransitionKnownFramesAreTrustedOnlyWhenAsked() {
        let idle = LayoutFrameReadPolicy(duringTransition: false)
        XCTAssertFalse(idle.trustsKnownFrames(requested: false))
        XCTAssertTrue(idle.trustsKnownFrames(requested: true), "a slide in flight still trusts them")
    }

    func testTheFrameReadKeepsItsOwnStallLabel() {
        XCTAssertEqual(OverviewSection.layoutFrameRead.name, "layout_frame_read")
    }
}
