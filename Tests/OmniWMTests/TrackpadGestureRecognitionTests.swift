// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Which trackpad swipes the product recognises, and what they do to the strip. Pure decisions only:
/// nothing here touches a trackpad, a window or the event tap.
@MainActor
final class TrackpadGestureRecognitionTests: XCTestCase {
    /// The configuration the controller builds from the fixed settings while Overview is closed.
    private var closedOverviewConfig: TrackpadGestureIntent.Config {
        TrackpadGestureIntent.Config(
            columnScrollEnabled: FixedSettings.trackpadScrollEnabled,
            columnScrollFingerCount: FixedSettings.trackpadScrollFingerCount.rawValue,
            overviewAction: .open,
            overviewFingerCount: FixedSettings.overviewGestureFingerCount.rawValue
        )
    }

    /// The configuration while Overview is open: strip scrolling is off and a swipe down closes it.
    private var openOverviewConfig: TrackpadGestureIntent.Config {
        var config = closedOverviewConfig
        config.columnScrollEnabled = false
        config.overviewAction = .close
        return config
    }

    private func resolve(
        _ config: TrackpadGestureIntent.Config,
        fingers: Int,
        dx: CGFloat,
        dy: CGFloat
    ) -> TrackpadGestureMode? {
        TrackpadGestureIntent.resolveMode(
            config,
            fingerCount: fingers,
            cumulativeTranslation: CGVector(dx: dx, dy: dy),
            columnScrollAxis: .horizontal,
            columnContextAvailable: true
        )
    }

    // MARK: What the product listens for

    func testThreeFingersScrollTheStripAndOpenOverviewWhileTwoAndFourFingersDoNothing() {
        XCTAssertEqual(FixedSettings.trackpadScrollFingerCount.rawValue, 3)
        XCTAssertEqual(FixedSettings.overviewGestureFingerCount.rawValue, 3)
        let config = closedOverviewConfig

        XCTAssertTrue(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 3))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 1))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 2))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 4))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 5))
    }

    func testOnlyThreeFingersCanBecomeAGestureCandidate() {
        let config = closedOverviewConfig

        XCTAssertTrue(TrackpadGestureIntent.hasCandidateMode(config, fingerCount: 3, columnContextAvailable: true))
        for fingers in [1, 2, 4, 5] {
            XCTAssertFalse(
                TrackpadGestureIntent.hasCandidateMode(config, fingerCount: fingers, columnContextAvailable: true),
                "\(fingers) fingers"
            )
        }
    }

    func testWithoutAStripOnlyOverviewIsACandidate() {
        let config = closedOverviewConfig

        XCTAssertTrue(TrackpadGestureIntent.hasCandidateMode(config, fingerCount: 3, columnContextAvailable: false))
        XCTAssertNil(resolveWithoutStrip(config, dx: 120, dy: 0))
        XCTAssertEqual(resolveWithoutStrip(config, dx: 0, dy: 120), .overview(.open))
    }

    private func resolveWithoutStrip(_ config: TrackpadGestureIntent.Config, dx: CGFloat, dy: CGFloat) -> TrackpadGestureMode? {
        TrackpadGestureIntent.resolveMode(
            config,
            fingerCount: 3,
            cumulativeTranslation: CGVector(dx: dx, dy: dy),
            columnScrollAxis: .horizontal,
            columnContextAvailable: false
        )
    }

    func testTwoAndFourFingerSwipesNeverResolveToAMode() {
        let config = closedOverviewConfig

        for fingers in [1, 2, 4, 5] {
            XCTAssertNil(resolve(config, fingers: fingers, dx: 200, dy: 0), "\(fingers) fingers sideways")
            XCTAssertNil(resolve(config, fingers: fingers, dx: 0, dy: 200), "\(fingers) fingers up")
            XCTAssertNil(resolve(config, fingers: fingers, dx: 0, dy: -200), "\(fingers) fingers down")
        }
    }

    func testTwoFingersAreLeftToTheAppForScrolling() {
        let config = closedOverviewConfig

        XCTAssertFalse(TrackpadGestureIntent.directionMayStillResolve(
            config, fingerCount: 2, cumulativeTranslation: CGVector(dx: 10, dy: 10)
        ))
    }

    // MARK: Three fingers sideways scroll the strip

    func testAThreeFingerHorizontalSwipeScrollsTheStripInEitherDirection() {
        let config = closedOverviewConfig

        XCTAssertEqual(resolve(config, fingers: 3, dx: 60, dy: 4), .columnScroll)
        XCTAssertEqual(resolve(config, fingers: 3, dx: -60, dy: -4), .columnScroll)
    }

    func testAMostlyHorizontalSwipeStillScrollsTheStrip() {
        XCTAssertEqual(resolve(closedOverviewConfig, fingers: 3, dx: 80, dy: 70), .columnScroll)
    }

    func testAThreeFingerVerticalSwipeNeverScrollsTheStrip() {
        let config = closedOverviewConfig

        XCTAssertNotEqual(resolve(config, fingers: 3, dx: 3, dy: 80), .columnScroll)
        XCTAssertNotEqual(resolve(config, fingers: 3, dx: 3, dy: -80), .columnScroll)
    }

    func testStripScrollingIsOffWhileOverviewIsOpen() {
        XCTAssertNil(resolve(openOverviewConfig, fingers: 3, dx: 120, dy: 0))
    }

    // MARK: Three fingers up and down open and close Overview

    func testASwipeUpOpensOverviewWhenItIsClosed() {
        XCTAssertEqual(resolve(closedOverviewConfig, fingers: 3, dx: 2, dy: 60), .overview(.open))
    }

    func testASwipeDownDoesNotOpenOverviewWhenItIsClosed() {
        XCTAssertNil(resolve(closedOverviewConfig, fingers: 3, dx: 2, dy: -60))
    }

    func testASwipeDownClosesOverviewWhenItIsOpen() {
        XCTAssertEqual(resolve(openOverviewConfig, fingers: 3, dx: 2, dy: -60), .overview(.close))
    }

    func testASwipeUpDoesNotCloseOverviewWhenItIsOpen() {
        XCTAssertNil(resolve(openOverviewConfig, fingers: 3, dx: 2, dy: 60))
    }

    func testOverviewSwipeNeedsAVerticalDominantMovement() {
        let config = closedOverviewConfig

        XCTAssertEqual(resolve(config, fingers: 3, dx: 20, dy: 21), .overview(.open))
        XCTAssertEqual(resolve(config, fingers: 3, dx: 21, dy: 20), .columnScroll)
    }

    func testOverviewOpensOnlyAfterTheSwipeTravelsFarEnough() {
        XCTAssertFalse(TrackpadGestureIntent.overviewTriggered(action: .open, translation: CGPoint(x: 0, y: 5)))
        XCTAssertTrue(TrackpadGestureIntent.overviewTriggered(action: .open, translation: CGPoint(x: 0, y: 60)))
        XCTAssertFalse(TrackpadGestureIntent.overviewTriggered(action: .open, translation: CGPoint(x: 0, y: -60)))
        XCTAssertFalse(TrackpadGestureIntent.overviewTriggered(action: .close, translation: CGPoint(x: 0, y: -5)))
        XCTAssertTrue(TrackpadGestureIntent.overviewTriggered(action: .close, translation: CGPoint(x: 0, y: -60)))
        XCTAssertFalse(TrackpadGestureIntent.overviewTriggered(action: .close, translation: CGPoint(x: 0, y: 60)))
    }

    func testOverviewSwipeDoesNotTriggerWhenTheSidewaysTravelIsLarger() {
        XCTAssertFalse(TrackpadGestureIntent.overviewTriggered(
            action: .open, translation: CGPoint(x: 100, y: 60)
        ))
    }

    func testADiagonalStartOnThreeFingersWaitsBeforeDeciding() {
        let config = closedOverviewConfig

        XCTAssertTrue(TrackpadGestureIntent.directionMayStillResolve(
            config, fingerCount: 3, cumulativeTranslation: CGVector(dx: 12, dy: 10)
        ))
        XCTAssertFalse(TrackpadGestureIntent.directionMayStillResolve(
            config, fingerCount: 3, cumulativeTranslation: CGVector(dx: 80, dy: 70)
        ))
        XCTAssertFalse(TrackpadGestureIntent.directionMayStillResolve(
            config, fingerCount: 3, cumulativeTranslation: CGVector(dx: 40, dy: 2)
        ))
    }

    // MARK: Fingers on the glass

    private func touch(_ x: CGFloat, _ y: CGFloat, phase: NSTouch.Phase = .moved) -> MouseEventHandler.GestureTouchSample {
        MouseEventHandler.GestureTouchSample(phase: phase, normalizedPosition: CGPoint(x: x, y: y))
    }

    func testTheGestureAnchorIsTheAverageOfExactlyTheRequiredFingers() throws {
        let touches = [touch(0.2, 0.4), touch(0.4, 0.6), touch(0.6, 0.8)]

        let average = try XCTUnwrap(MouseEventHandler.averageGestureTouchPosition(requiredFingers: 3, touches: touches))

        XCTAssertEqual(average.x, 0.4, accuracy: 1e-9)
        XCTAssertEqual(average.y, 0.6, accuracy: 1e-9)
    }

    func testAFourthFingerCancelsTheAverageOfAThreeFingerGesture() {
        let touches = [touch(0.2, 0.2), touch(0.4, 0.4), touch(0.6, 0.6), touch(0.8, 0.8)]

        XCTAssertNil(MouseEventHandler.averageGestureTouchPosition(requiredFingers: 3, touches: touches))
    }

    func testALiftedFingerCancelsTheAverageOfAThreeFingerGesture() {
        let touches = [touch(0.2, 0.2), touch(0.4, 0.4)]

        XCTAssertNil(MouseEventHandler.averageGestureTouchPosition(requiredFingers: 3, touches: touches))
    }

    func testFingersThatHaveEndedAreNotCounted() throws {
        let touches = [touch(0.2, 0.2), touch(0.4, 0.4), touch(0.6, 0.6), touch(0.9, 0.9, phase: .ended)]

        let average = try XCTUnwrap(MouseEventHandler.averageGestureTouchPosition(requiredFingers: 3, touches: touches))

        XCTAssertEqual(average.x, 0.4, accuracy: 1e-9)
        XCTAssertEqual(MouseEventHandler.activeTouchCount(in: touches), 3)
    }

    func testATouchWithoutAPositionCancelsTheAverage() {
        let touches = [
            touch(0.2, 0.2),
            touch(0.4, 0.4),
            MouseEventHandler.GestureTouchSample(phase: .moved, normalizedPosition: nil)
        ]

        XCTAssertNil(MouseEventHandler.averageGestureTouchPosition(requiredFingers: 3, touches: touches))
    }

    func testActiveTouchCountIgnoresEndedAndCancelledTouches() {
        let touches = [touch(0, 0), touch(0, 0, phase: .ended), touch(0, 0, phase: .cancelled), touch(0, 0, phase: .began)]

        XCTAssertEqual(MouseEventHandler.activeTouchCount(in: touches), 2)
    }

    // MARK: Which way the strip moves

    func testTheStripMovesOppositeTheFingersBecauseScrollIsInverted() {
        XCTAssertTrue(FixedSettings.trackpadScrollInverted)

        let rightwardSwipe = TrackpadGestureIntent.scrollDeltaUnits(
            primaryDelta: 10, sensitivity: CGFloat(FixedSettings.trackpadScrollSensitivity),
            inverted: FixedSettings.trackpadScrollInverted
        )
        let leftwardSwipe = TrackpadGestureIntent.scrollDeltaUnits(
            primaryDelta: -10, sensitivity: CGFloat(FixedSettings.trackpadScrollSensitivity),
            inverted: FixedSettings.trackpadScrollInverted
        )

        XCTAssertEqual(rightwardSwipe, -50)
        XCTAssertEqual(leftwardSwipe, 50)
    }

    func testTurningInversionOffMakesTheStripFollowTheFingers() {
        XCTAssertEqual(TrackpadGestureIntent.scrollDeltaUnits(primaryDelta: 10, sensitivity: 5, inverted: false), 50)
        XCTAssertEqual(TrackpadGestureIntent.scrollDeltaUnits(primaryDelta: -10, sensitivity: 5, inverted: false), -50)
    }

    func testScrollSensitivityScalesTheMovement() {
        XCTAssertEqual(TrackpadGestureIntent.scrollDeltaUnits(primaryDelta: 4, sensitivity: 2.5, inverted: false), 10)
        XCTAssertEqual(TrackpadGestureIntent.scrollDeltaUnits(primaryDelta: 0, sensitivity: 5, inverted: true), 0)
    }
}
