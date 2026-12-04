// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// The drag target state machine, driven like the drag session drives it: every sample gets the arrangement drawn
/// for the target committed so far. The strip is one line of four 200-point columns, 24 apart, from x 50, y 200...400,
/// in a 1400 x 600 screen; a 200-point dragged window. Committing `.column(k)` draws its slot at the k-th place and
/// moves the later columns right; `.row(column:row:)` halves that column, the slot taking the top or bottom half.
@MainActor
final class OverviewDropTrackerTests: XCTestCase {
    private let handles = (1 ... 4).map { WindowHandle(id: WindowToken(pid: 7_301, windowId: $0)) }
    private let line = CGRect(x: 0, y: 200, width: 1_400, height: 200)
    private static let pitch: CGFloat = 224

    /// The arrangement drawn when `placement` is shown.
    private func scene(_ placement: OverviewDropPlacement?) -> OverviewDropScene {
        var x: CGFloat = 50
        var columns: [OverviewDropScene.Column] = []
        var slot: CGRect?
        for index in 0 ... handles.count {
            if placement == .column(index) {
                slot = CGRect(x: x, y: line.minY, width: 200, height: line.height)
                x += Self.pitch
            }
            guard index < handles.count else { break }
            let frame = CGRect(x: x, y: line.minY, width: 200, height: line.height)
            var card = frame
            if case let .row(column, row) = placement, column == index {
                let half = (line.height - 12) / 2
                let top = CGRect(x: x, y: line.maxY - half, width: 200, height: half)
                let bottom = CGRect(x: x, y: line.minY, width: 200, height: half)
                card = row == 0 ? bottom : top
                slot = row == 0 ? top : bottom
            }
            columns.append(.init(
                frame: frame,
                windows: [.init(handle: handles[index], frame: card)],
                members: [handles[index]]
            ))
            x += Self.pitch
        }
        return OverviewDropScene(
            bounds: CGRect(x: 0, y: 0, width: 1_400, height: 600),
            columns: columns,
            lineFrames: [line],
            shown: placement,
            slot: slot
        )
    }

    /// Drives a tracker with timed samples, redrawing after every change, and counts the changes.
    private struct Drive {
        var tracker: OverviewDropTracker
        var changes: [OverviewDropPlacement?] = []
        let scene: (OverviewDropPlacement?) -> OverviewDropScene

        mutating func sample(_ point: CGPoint, at time: TimeInterval) {
            if tracker.update(pointer: point, at: time, in: scene(tracker.committed)) {
                changes.append(tracker.committed)
            }
        }

        /// Samples every 8 ms (a 120 Hz pointer) from `from` to `to` over `duration`, starting at `start`.
        mutating func move(from: CGPoint, to: CGPoint, start: TimeInterval, duration: TimeInterval) -> TimeInterval {
            let steps = max(1, Int((duration / 0.008).rounded()))
            for step in 0 ... steps {
                let share = CGFloat(step) / CGFloat(steps)
                sample(
                    CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share),
                    at: start + duration * Double(share)
                )
            }
            return start + duration
        }

        /// Holds the pointer still at `point`, sampled every 8 ms.
        mutating func hold(_ point: CGPoint, from start: TimeInterval, for duration: TimeInterval) -> TimeInterval {
            var time = start
            while time < start + duration {
                time += 0.008
                sample(point, at: time)
            }
            return time
        }
    }

    /// The dragged window comes from the end of the strip.
    private func drive(origin: OverviewDropPlacement? = .column(4)) -> Drive {
        Drive(tracker: OverviewDropTracker(origin: origin), scene: scene)
    }

    /// Left half of the i-th column as drawn before any change, at mid height (outside the stacking bands).
    private func leftHalf(_ index: Int) -> CGPoint {
        CGPoint(x: 50 + Self.pitch * CGFloat(index) + 50, y: 300)
    }

    // MARK: Dwell

    func testANewTargetIsAdoptedOnlyAfterTheDwell() {
        var drive = drive()
        drive.sample(leftHalf(1), at: 0)
        drive.sample(leftHalf(1), at: OverviewDropTracker.dwell - 0.01)
        XCTAssertEqual(drive.tracker.committed, .column(4))
        XCTAssertEqual(drive.tracker.candidate?.placement, .column(1))
        XCTAssertEqual(drive.tracker.nextDeadline, OverviewDropTracker.dwell)
        drive.sample(leftHalf(1), at: OverviewDropTracker.dwell)
        XCTAssertEqual(drive.changes, [.column(1)])
    }

    func testTheDwellStartsAgainWhenTheZoneUnderThePointerChanges() {
        var drive = drive()
        drive.sample(leftHalf(1), at: 0)
        drive.sample(leftHalf(2), at: 0.06)
        drive.sample(leftHalf(2), at: 0.12)
        XCTAssertTrue(drive.changes.isEmpty, "0.06 s in the second zone is not yet a dwell")
        drive.sample(leftHalf(2), at: 0.06 + OverviewDropTracker.dwell)
        XCTAssertEqual(drive.changes, [.column(2)])
    }

    func testAFastSweepAcrossTheStripRearrangesNothingUntilThePointerStops() {
        var drive = drive()
        // 3.5 points per millisecond (a screen width in about a third of a second) across three columns: each place
        // (from the middle of one column to the middle of the next, 224 points) is crossed in 64 ms.
        let end = CGPoint(x: 760, y: 300)
        let stopped = drive.move(from: CGPoint(x: 60, y: 300), to: end, start: 0, duration: 0.2)
        XCTAssertTrue(drive.changes.isEmpty)
        _ = drive.hold(end, from: stopped, for: 0.5)
        XCTAssertEqual(drive.changes, [.column(3)])
    }

    // MARK: Still pointer

    func testAStillPointerChangesNothingAfterTheFirstChange() {
        for x in stride(from: CGFloat(60), through: 900, by: 37) {
            var drive = drive()
            let point = CGPoint(x: x, y: 300)
            _ = drive.hold(point, from: 0, for: 2)
            XCTAssertLessThanOrEqual(drive.changes.count, 1, "x \(x)")
        }
    }

    // MARK: Sticky slot

    func testThePointerInsideTheSlotOrItsMarginHoldsTheTarget() {
        var drive = drive(origin: .column(4))
        // Stack under the second column: its card is halved and the slot is its lower half.
        let below = CGPoint(x: 50 + Self.pitch + 100, y: 210)
        _ = drive.hold(below, from: 0, for: 0.2)
        XCTAssertEqual(drive.changes, [.row(column: 1, row: 1)])
        let slot = try? XCTUnwrap(scene(.row(column: 1, row: 1)).slot)
        XCTAssertNotNil(slot)
        guard let slot else { return }
        // Just left of the slot, inside the margin: drawn there is the second column's left half, a new column, but
        // the slot holds.
        let margin = max(OverviewDropTracker.slotMargin, min(slot.width, slot.height) * OverviewDropTracker.slotMarginShare)
        XCTAssertEqual(margin, 0.2 * 94, accuracy: 0.001)
        let inMargin = CGPoint(x: slot.minX + 2, y: slot.midY)
        let beside = CGPoint(x: slot.minX - margin + 1, y: slot.midY)
        XCTAssertEqual(OverviewDropResolver.placement(at: inMargin, in: scene(.row(column: 1, row: 1))), .column(1))
        XCTAssertEqual(OverviewDropResolver.placement(at: beside, in: scene(.row(column: 1, row: 1))), .column(1))
        var time = drive.move(from: below, to: inMargin, start: 0.2, duration: 0.1)
        time = drive.hold(beside, from: time, for: 1)
        XCTAssertEqual(drive.changes, [.row(column: 1, row: 1)])
        // Clearly out of it, the new target is adopted after the dwell.
        let out = CGPoint(x: slot.minX - margin - 4, y: slot.midY)
        _ = drive.hold(out, from: time, for: 0.2)
        XCTAssertEqual(drive.changes, [.row(column: 1, row: 1), .column(1)])
    }

    // MARK: Movement gate

    func testNoChangeUntilThePointerHasMovedTenPointsFromTheLastChange() {
        // A scene with no slot near the pointer, whose cards moved so the point under the still pointer now means
        // stacking on a card that slid under it.
        let point = CGPoint(x: 300, y: 390)
        let slid = OverviewDropScene(
            bounds: CGRect(x: 0, y: 0, width: 1_400, height: 600),
            columns: [.init(
                frame: CGRect(x: 200, y: 200, width: 200, height: 200),
                windows: [.init(handle: handles[0], frame: CGRect(x: 200, y: 200, width: 200, height: 200))],
                members: [handles[0]]
            )],
            lineFrames: [line],
            shown: .column(0)
        )
        var tracker = OverviewDropTracker(origin: .column(1))
        tracker.commit(.column(0), at: point)
        var time: TimeInterval = 0
        while time < 1 {
            time += 0.008
            XCTAssertFalse(tracker.update(pointer: point, at: time, in: slid))
        }
        // 9 points away is still inside the gate.
        let near = CGPoint(x: point.x + 9, y: point.y)
        XCTAssertFalse(tracker.update(pointer: near, at: 1.1, in: slid))
        XCTAssertFalse(tracker.update(pointer: near, at: 1.3, in: slid))
        // 10 points away the stacking band counts, after its dwell.
        let away = CGPoint(x: point.x + OverviewDropTracker.movementGate, y: point.y)
        XCTAssertFalse(tracker.update(pointer: away, at: 1.4, in: slid))
        XCTAssertTrue(tracker.update(pointer: away, at: 1.4 + OverviewDropTracker.dwell, in: slid))
        XCTAssertEqual(tracker.committed, .row(column: 0, row: 0))
    }

    // MARK: Release

    func testReleaseCommitsTheShownTargetUnlessTheCandidateCompletedItsFullDwell() {
        var quick = drive()
        quick.sample(leftHalf(1), at: 0)
        let early = quick.tracker.release(pointer: leftHalf(1), at: 0.03, in: scene(.column(4)))
        XCTAssertEqual(early, .column(4))

        // 40 ms is no longer enough: the target was never shown.
        var almost = drive()
        almost.sample(leftHalf(1), at: 0)
        let notYet = almost.tracker.release(pointer: leftHalf(1), at: 0.04, in: scene(.column(4)))
        XCTAssertEqual(notYet, .column(4))

        var settled = drive()
        settled.sample(leftHalf(1), at: 0)
        let late = settled.tracker.release(
            pointer: leftHalf(1), at: OverviewDropTracker.dwell, in: scene(.column(4))
        )
        XCTAssertEqual(late, .column(1))
    }

    // MARK: Identity

    /// After the slot opens before the second column, the right half of the first column, the gap and the left half
    /// of the second are all that same place: moving across them adopts nothing.
    func testEquivalentNamesForTheShownPlaceAreNotANewTarget() {
        var drive = drive()
        let time = drive.hold(leftHalf(1), from: 0, for: 0.2)
        XCTAssertEqual(drive.changes, [.column(1)])
        let shown = scene(.column(1))
        let rightOfFirst = CGPoint(x: 200, y: 300)
        let leftOfSecond = CGPoint(x: 50 + 2 * Self.pitch + 40, y: 300)
        XCTAssertEqual(OverviewDropResolver.placement(at: rightOfFirst, in: shown), .column(1))
        XCTAssertEqual(OverviewDropResolver.placement(at: leftOfSecond, in: shown), .column(1))
        var moving = drive
        _ = moving.move(from: rightOfFirst, to: leftOfSecond, start: time, duration: 1)
        XCTAssertEqual(moving.changes, [.column(1)])
        XCTAssertNil(moving.tracker.candidate)
    }

    // MARK: The reported cycling

    /// The owner's report: dragging a window between two others kept cycling between the right place, stacking and
    /// no change. Here the user drags the last window slowly towards the gap between the first two columns, holds it
    /// there, then nudges it onto the slot that opened. It settles on the gap and stays there.
    func testHoldingAtAVisibleGapSettles() {
        var drive = drive()
        let gap = CGPoint(x: 262, y: 300)
        var time = drive.move(from: CGPoint(x: 1_000, y: 300), to: gap, start: 0, duration: 2.5)
        let approach = drive.changes.count
        XCTAssertEqual(drive.tracker.committed, .column(1))
        time = drive.hold(gap, from: time, for: 1.5)
        XCTAssertEqual(drive.changes.count, approach, "nothing changes while it is held at the gap")
        // Aiming at the slot as drawn (the pre-drag strip had the second column's middle there).
        let slot = try? XCTUnwrap(scene(.column(1)).slot)
        guard let slot else { return }
        time = drive.move(from: gap, to: CGPoint(x: slot.midX, y: slot.midY), start: time, duration: 0.6)
        _ = drive.hold(CGPoint(x: slot.midX, y: slot.midY), from: time, for: 1)
        XCTAssertEqual(drive.changes.count, approach)
        XCTAssertEqual(drive.tracker.committed, .column(1))
        // Nowhere along the way did it go back to a target it had left.
        let committed = drive.changes.compactMap { $0 }
        XCTAssertEqual(Set(committed).count, committed.count, "\(committed)")
    }
}
