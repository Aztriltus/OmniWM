// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Option+Shift with the mouse wheel scrolls the strip; every other wheel event is left to the app.
final class MouseWheelStripScrollTests: XCTestCase {
    private let required = FixedSettings.mouseWheelScrollModifier.cgEventFlag

    private func matches(_ flags: CGEventFlags) -> Bool {
        MouseEventHandler.mouseWheelModifiersMatch(flags, required: required)
    }

    // MARK: Which events scroll

    func testTheProductBindsOptionShift() {
        XCTAssertEqual(FixedSettings.mouseWheelScrollModifier, .optionShift)
        XCTAssertEqual(required, [.maskAlternate, .maskShift])
    }

    func testOptionShiftWheelEventsScrollTheStrip() {
        XCTAssertTrue(matches([.maskAlternate, .maskShift]))
    }

    func testAPlainWheelEventPassesThrough() {
        XCTAssertFalse(matches([]))
    }

    func testOptionAloneOrShiftAlonePassThrough() {
        XCTAssertFalse(matches(.maskAlternate))
        XCTAssertFalse(matches(.maskShift))
    }

    func testAnExtraModifierMakesTheWheelPassThrough() {
        XCTAssertFalse(matches([.maskAlternate, .maskShift, .maskCommand]))
        XCTAssertFalse(matches([.maskAlternate, .maskShift, .maskControl]))
        XCTAssertFalse(matches([.maskCommand]))
        XCTAssertFalse(matches([.maskControl]))
    }

    func testCapsLockDoesNotStopTheStripScrolling() {
        XCTAssertTrue(matches([.maskAlternate, .maskShift, .maskAlphaShift]))
    }

    func testOnlyAMatchingWheelEventIsSwallowedFromTheApp() {
        XCTAssertTrue(MouseEventHandler.ScrollDecision.wheelBinding.suppresses)
        XCTAssertFalse(MouseEventHandler.ScrollDecision.modifierMismatch.suppresses)
        XCTAssertFalse(MouseEventHandler.ScrollDecision.wheelUnclaimed.suppresses)
        XCTAssertFalse(MouseEventHandler.ScrollDecision.wheelDisabled.suppresses)
    }

    // MARK: Which axis and which way

    func testHorizontalWheelDeltaIsUsedWhenPresent() {
        let delta = MouseEventHandler.resolvedMouseWheelColumnDelta(deltaX: 3, deltaY: 9, allowVerticalFallback: true)

        XCTAssertEqual(delta, .init(axis: .horizontal, value: 3))
    }

    func testVerticalWheelDeltaIsUsedWhenShiftTurnsItIntoTheFallback() {
        let delta = MouseEventHandler.resolvedMouseWheelColumnDelta(deltaX: 0, deltaY: -4, allowVerticalFallback: true)

        XCTAssertEqual(delta, .init(axis: .vertical, value: -4))
    }

    func testVerticalWheelDeltaIsIgnoredWithoutShift() {
        XCTAssertNil(MouseEventHandler.resolvedMouseWheelColumnDelta(deltaX: 0, deltaY: -4, allowVerticalFallback: false))
    }

    func testAnIdleWheelScrollsNothing() {
        XCTAssertNil(MouseEventHandler.resolvedMouseWheelColumnDelta(deltaX: 0, deltaY: 0, allowVerticalFallback: true))
        XCTAssertNil(MouseEventHandler.resolvedMouseWheelColumnDelta(
            deltaX: 0.0005, deltaY: 0.0005, allowVerticalFallback: true
        ))
    }

    func testOneNotchOfAWheelIsOneTickInTheDirectionItTurned() {
        var forward = NiriScrollTracker(tick: niriWheelScrollTickAmount)
        var backward = NiriScrollTracker(tick: niriWheelScrollTickAmount)
        let notch = MouseEventHandler.resolvedWheelAxisDelta(pointDelta: 1, fixedPointDelta: 0, isContinuous: false)
        let reverse = MouseEventHandler.resolvedWheelAxisDelta(pointDelta: -1, fixedPointDelta: 0, isContinuous: false)

        XCTAssertEqual(forward.accumulate(notch), 1)
        XCTAssertEqual(backward.accumulate(reverse), -1)
    }

    func testAFreeSpinningWheelNeedsAFullNotchOfMovementBeforeItScrolls() {
        var tracker = NiriScrollTracker(tick: niriWheelScrollTickAmount)

        XCTAssertEqual(tracker.accumulate(40), 0)
        XCTAssertEqual(tracker.accumulate(40), 0)
        XCTAssertEqual(tracker.accumulate(40), 1)
    }

    func testTurningTheWheelTheOtherWayDropsTheMovementAlreadyBuiltUp() {
        var tracker = NiriScrollTracker(tick: niriWheelScrollTickAmount)

        XCTAssertEqual(tracker.accumulate(100), 0)
        XCTAssertEqual(tracker.accumulate(-100), 0)
        XCTAssertEqual(tracker.accumulate(-100), -1)
    }
}
