// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class OverviewStripRubberBandTests: XCTestCase {
    private let range: ClosedRange<CGFloat> = -300 ... 200
    private let span: CGFloat = 1_000

    func testPanInsideTheRangeMovesTheStripWithoutStretching() {
        let step = OverviewStripRubberBand.step(delta: -120, overshoot: 0, range: range, span: span)
        XCTAssertEqual(step, .init(pan: -120, overshoot: 0))
    }

    func testPullPastTheFarEndMovesToTheEndThenStretchesWithResistance() {
        let step = OverviewStripRubberBand.step(delta: 500, overshoot: 0, range: range, span: span)
        XCTAssertEqual(step.pan, 200)
        XCTAssertGreaterThan(step.overshoot, 0)
        XCTAssertLessThan(step.overshoot, 300, "the stretch shows less than the 300 points the fingers moved")
    }

    func testPullPastTheNearEndStretchesNegatively() {
        let step = OverviewStripRubberBand.step(delta: -450, overshoot: 0, range: range, span: span)
        XCTAssertEqual(step.pan, -300)
        XCTAssertLessThan(step.overshoot, 0)
        XCTAssertGreaterThan(step.overshoot, -150)
    }

    func testResistanceGrowsAndNeverPassesAFixedFractionOfTheSpan() {
        var held: CGFloat = 0
        var previousGain = CGFloat.infinity
        for _ in 0 ..< 200 {
            let next = OverviewStripRubberBand.step(delta: 40, overshoot: held, range: 0 ... 0, span: span)
            let gain = next.overshoot - held
            XCTAssertGreaterThanOrEqual(gain, 0)
            XCTAssertLessThanOrEqual(gain, previousGain + 0.0001, "each further pull shows less than the last")
            previousGain = gain
            held = next.overshoot
        }
        XCTAssertLessThan(held, span * 0.3)
    }

    func testPullingBackUnwindsTheStretchBeforeMovingTheStrip() {
        let stretched = OverviewStripRubberBand.step(delta: 400, overshoot: 0, range: 0 ... 0, span: span)
        let partlyBack = OverviewStripRubberBand.step(
            delta: -100, overshoot: stretched.overshoot, range: -300 ... 0, span: span
        )
        XCTAssertEqual(partlyBack.pan, 0)
        XCTAssertGreaterThan(partlyBack.overshoot, 0)
        XCTAssertLessThan(partlyBack.overshoot, stretched.overshoot)

        let pastZero = OverviewStripRubberBand.step(
            delta: -550, overshoot: stretched.overshoot, range: -300 ... 0, span: span
        )
        XCTAssertEqual(pastZero.overshoot, 0)
        XCTAssertEqual(pastZero.pan, -150, accuracy: 0.001, "what is left after the stretch unwinds pans the strip")

        let pastTheNearEnd = OverviewStripRubberBand.step(
            delta: -1_000, overshoot: stretched.overshoot, range: -300 ... 0, span: span
        )
        XCTAssertEqual(pastTheNearEnd.pan, -300)
        XCTAssertLessThan(pastTheNearEnd.overshoot, 0, "a long pull back stretches the other end")
    }

    func testStretchAndOvershootAreInverses() {
        for stretch: CGFloat in [-400, -35, 0, 12, 90, 600] {
            let shown = OverviewStripRubberBand.overshoot(forStretch: stretch, span: span)
            XCTAssertEqual(OverviewStripRubberBand.stretch(forOvershoot: shown, span: span), stretch, accuracy: 0.001)
        }
    }

    func testUnusableInputsLeaveTheStripAlone() {
        XCTAssertEqual(
            OverviewStripRubberBand.step(delta: 50, overshoot: 0, range: range, span: 0),
            .init(pan: 0, overshoot: 0)
        )
        XCTAssertEqual(
            OverviewStripRubberBand.step(delta: .nan, overshoot: 12, range: range, span: span),
            .init(pan: 0, overshoot: 12)
        )
        XCTAssertEqual(OverviewStripRubberBand.overshoot(forStretch: 10, span: 0), 0)
    }
}
