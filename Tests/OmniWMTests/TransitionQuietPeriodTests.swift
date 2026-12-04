// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The event intake's quiet period during Overview transitions: held events come back in order, urgent ones pass, and
/// nothing waits longer than the cap.
final class IntakeQuietPeriodTests: XCTestCase {
    /// Negative numbers stand for urgent events.
    private func isUrgent(_ event: Int) -> Bool {
        event < 0
    }

    func testOutsideAPeriodEverythingIsDeliveredAsItCame() {
        var quiet = IntakeQuietPeriod<Int>()
        XCTAssertEqual(quiet.route([1, -2, 3], now: 0, isUrgent: isUrgent), [1, -2, 3])
        XCTAssertFalse(quiet.isActive)
    }

    func testHeldEventsComeBackInArrivalOrderBeforeNewerOnes() {
        var quiet = IntakeQuietPeriod<Int>()
        quiet.begin(now: 10)
        XCTAssertEqual(quiet.route([1, 2], now: 10.1, isUrgent: isUrgent), [])
        XCTAssertEqual(quiet.route([3], now: 10.2, isUrgent: isUrgent), [])
        quiet.end()
        XCTAssertEqual(quiet.route([4, 5], now: 10.3, isUrgent: isUrgent), [1, 2, 3, 4, 5])
        XCTAssertEqual(quiet.route([6], now: 10.4, isUrgent: isUrgent), [6])
        XCTAssertEqual(quiet.heldTotal, 3)
    }

    func testUrgentEventsPassWhileTheRestWait() {
        var quiet = IntakeQuietPeriod<Int>()
        quiet.begin(now: 0)
        XCTAssertEqual(quiet.route([1, -2, 3, -4], now: 0.1, isUrgent: isUrgent), [-2, -4])
        XCTAssertEqual(quiet.held, [1, 3])
        quiet.end()
        XCTAssertEqual(quiet.route([], now: 0.2, isUrgent: isUrgent), [1, 3])
    }

    func testTheCapDeliversEverythingAndStopsHolding() {
        var quiet = IntakeQuietPeriod<Int>()
        quiet.begin(now: 0)
        XCTAssertEqual(quiet.route([1], now: 0.5, isUrgent: isUrgent), [])
        XCTAssertFalse(quiet.hasExpired(now: 0.99))
        XCTAssertTrue(quiet.hasExpired(now: IntakeQuietPeriod<Int>.hardCap))
        XCTAssertEqual(quiet.route([2], now: 1.0, isUrgent: isUrgent), [1, 2])
        XCTAssertFalse(quiet.isActive)
        XCTAssertEqual(quiet.route([3], now: 1.1, isUrgent: isUrgent), [3])
    }

    func testBeginningAgainDoesNotPushTheCapBack() {
        var quiet = IntakeQuietPeriod<Int>()
        quiet.begin(now: 0)
        quiet.begin(now: 0.8)
        XCTAssertEqual(quiet.startedAt, 0)
        XCTAssertEqual(quiet.route([1], now: 0.9, isUrgent: isUrgent), [])
        XCTAssertEqual(quiet.route([], now: 1.0, isUrgent: isUrgent), [1])
    }

    func testClosingTakesEverythingHeld() {
        var quiet = IntakeQuietPeriod<Int>()
        quiet.begin(now: 0)
        _ = quiet.route([1, 2], now: 0.1, isUrgent: isUrgent)
        XCTAssertEqual(quiet.takeAll(), [1, 2])
        XCTAssertFalse(quiet.isActive)
        XCTAssertTrue(quiet.held.isEmpty)
    }

    func testDisplaySleepWakeTerminationAndInputAreUrgentWindowBookkeepingWaits() {
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(.systemSleep))
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(.systemWake))
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(.application(.terminated(pid: 4, frontmostPID: nil))))
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(.secureInputStateMayHaveChanged(session: 1)))
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(
            .mouseMoved(location: .zero, modifiersRawValue: 0, windowIdUnderPointer: nil)
        ))
        XCTAssertTrue(IntakeQuietPolicy.isUrgent(.leftMouseUp(location: .zero)))
        XCTAssertFalse(IntakeQuietPolicy.isUrgent(.cgs(.created(windowId: 7, spaceId: 1))))
        XCTAssertFalse(IntakeQuietPolicy.isUrgent(.cgs(.destroyed(windowId: 7, spaceId: 1))))
        XCTAssertFalse(IntakeQuietPolicy.isUrgent(.activeSpaceChanged))
        XCTAssertFalse(IntakeQuietPolicy.isUrgent(.application(.activated(pid: 4))))
        XCTAssertFalse(IntakeQuietPolicy.isUrgent(.application(.launched(pid: 4))))
    }
}

/// When the window-server subscription call may run.
final class WindowSubscriptionRefreshGateTests: XCTestCase {
    func testOutsideABatchOrTransitionARequestIsSentNow() {
        var gate = WindowSubscriptionRefreshGate()
        XCTAssertEqual(gate.request(), .submitNow)
        XCTAssertFalse(gate.pending)
    }

    func testRequestsDuringOneDrainBecomeOneCallAtItsEnd() {
        var gate = WindowSubscriptionRefreshGate()
        gate.beginBatch()
        var sentNow = 0
        for _ in 0 ..< 5 where gate.request() == .submitNow {
            sentNow += 1
        }
        XCTAssertEqual(sentNow, 0)
        XCTAssertTrue(gate.endBatch())
        XCTAssertFalse(gate.endBatch(), "a second end has nothing left to send")
    }

    func testADrainWithNoRequestSendsNothing() {
        var gate = WindowSubscriptionRefreshGate()
        gate.beginBatch()
        XCTAssertFalse(gate.endBatch())
    }

    func testRequestsDuringATransitionWaitForItsEndEvenAcrossDrains() {
        var gate = WindowSubscriptionRefreshGate()
        gate.beginQuiet()
        gate.beginBatch()
        XCTAssertEqual(gate.request(), .deferred)
        XCTAssertFalse(gate.endBatch(), "the drain ends inside the transition")
        XCTAssertEqual(gate.request(), .deferred)
        XCTAssertTrue(gate.endQuiet())
        XCTAssertEqual(gate.deferredDuringTransitions, 1)
        XCTAssertEqual(gate.request(), .submitNow)
    }

    func testATransitionWithNoRequestSendsNothing() {
        var gate = WindowSubscriptionRefreshGate()
        gate.beginQuiet()
        XCTAssertFalse(gate.endQuiet())
    }

    func testThisAppsOwnWindowsNeverConcernTheSubscription() {
        XCTAssertFalse(WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: true, isSubmitted: true, isTrackedOrPrepared: true
        ))
        XCTAssertFalse(WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: true, isSubmitted: false, isTrackedOrPrepared: false
        ))
    }

    func testOnlyWindowsInTheSetOrBeingAdmittedConcernIt() {
        XCTAssertFalse(WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: false, isSubmitted: false, isTrackedOrPrepared: false
        ))
        XCTAssertTrue(WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: false, isSubmitted: true, isTrackedOrPrepared: false
        ))
        XCTAssertTrue(WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: false, isSubmitted: false, isTrackedOrPrepared: true
        ))
    }
}

/// Overview takes keyboard input without ever activating the app.
final class OverviewKeyboardFocusPolicyTests: XCTestCase {
    func testKeyboardInputStartsOnlyOutsideTheFirstFrames() {
        let table: [(OverviewKeyboardFocusPolicy.Moment, Bool)] = [
            (.beginOpening, false),
            (.trackedFrame, false),
            (.keyboardOpen, true),
            (.swipeCommittedOpen, true),
            (.closeReversed, true),
            (.closing, false),
        ]
        for (moment, expected) in table {
            XCTAssertEqual(OverviewKeyboardFocusPolicy.takesKeyboardInput(at: moment), expected, "\(moment)")
            XCTAssertFalse(OverviewKeyboardFocusPolicy.activatesApplication(at: moment), "\(moment)")
        }
    }

    func testActivationIsHandedBackOnlyWhenThisAppBecameActive() {
        XCTAssertFalse(OverviewKeyboardFocusPolicy.restoresPreviousApplication(
            wantsRestore: true, previousApplicationKnown: true, thisAppIsActive: false
        ))
        XCTAssertTrue(OverviewKeyboardFocusPolicy.restoresPreviousApplication(
            wantsRestore: true, previousApplicationKnown: true, thisAppIsActive: true
        ))
        XCTAssertFalse(OverviewKeyboardFocusPolicy.restoresPreviousApplication(
            wantsRestore: false, previousApplicationKnown: true, thisAppIsActive: true
        ))
        XCTAssertFalse(OverviewKeyboardFocusPolicy.restoresPreviousApplication(
            wantsRestore: true, previousApplicationKnown: false, thisAppIsActive: true
        ))
    }
}
