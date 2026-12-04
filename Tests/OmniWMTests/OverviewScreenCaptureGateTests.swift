// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import QuartzCore
import XCTest

/// Nothing captures the screen while Overview is closed, so the recording indicator is off.
final class OverviewScreenCaptureGateTests: XCTestCase {
    func testCaptureIsAllowedOnlyWhileOverviewIsOpeningOpenOrClosing() {
        XCTAssertFalse(OverviewScreenCaptureGate.allowsCapture(in: .closed))
        XCTAssertTrue(OverviewScreenCaptureGate.allowsCapture(in: .opening))
        XCTAssertTrue(OverviewScreenCaptureGate.allowsCapture(in: .open))
        XCTAssertTrue(OverviewScreenCaptureGate.allowsCapture(in: .closing))
    }

    func testOverviewStatesMapToPhases() {
        XCTAssertEqual(OverviewCapturePhase(.closed, isArming: false), .closed)
        // The touch-down or shortcut that starts an open counts as opening.
        XCTAssertEqual(OverviewCapturePhase(.closed, isArming: true), .opening)
        XCTAssertEqual(OverviewCapturePhase(.opening, isArming: false), .opening)
        XCTAssertEqual(OverviewCapturePhase(.open, isArming: false), .open)
        XCTAssertEqual(OverviewCapturePhase(.closing(targetWindow: nil), isArming: false), .closing)
    }

    @MainActor
    func testArmingLapsesWhenNoOpenFollowsAndClosingEndsIt() {
        OverviewScreenCaptureGate.noteOverviewState(.closed)
        XCTAssertFalse(OverviewScreenCaptureGate.allowsCaptureNow)
        OverviewScreenCaptureGate.arm(now: CACurrentMediaTime())
        XCTAssertTrue(OverviewScreenCaptureGate.allowsCaptureNow)
        OverviewScreenCaptureGate.noteOverviewState(.closed)
        XCTAssertFalse(OverviewScreenCaptureGate.allowsCaptureNow)
        OverviewScreenCaptureGate.arm(now: CACurrentMediaTime() - OverviewScreenCaptureGate.armingLifetime - 0.01)
        XCTAssertFalse(OverviewScreenCaptureGate.allowsCaptureNow)
    }

    func testTheLeakLineNamesWhatIsStillAlive() {
        XCTAssertEqual(
            OverviewScreenCaptureGate.leakLine(streams: 0, captureListQueries: 0),
            "overview_capture_leak streams=0 capture_list_queries=0"
        )
        XCTAssertEqual(
            OverviewScreenCaptureGate.leakLine(streams: 2, captureListQueries: 1),
            "overview_capture_leak streams=2 capture_list_queries=1"
        )
    }
}
