// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Decides, from timed pointer samples, which drop target a drag in Overview shows. Pure and deterministic: it is fed
/// the arrangement drawn now (`OverviewDropScene`, the previewed outcome at the cards' target frames) with every
/// sample and answers with the committed placement; the caller solves and draws that placement and hands the new
/// arrangement back with the next sample.
///
/// The rules, in order, so cards moving under a still or slow pointer can never flip the target back and forth:
/// 1. **Sticky slot.** While the pointer is inside the reserved slot, grown by `slotMargin` (at least
///    `slotMarginShare` of its shorter side), the target does not change.
/// 2. **Movement gate.** After a change, nothing changes until the pointer has moved `movementGate` points from where
///    it was when the change happened.
/// 3. **Dwell.** A new target is adopted once the pointer has stayed in its zone for `dwell`; a different zone
///    starts the wait again, so a fast sweep across the strip rearranges nothing until the pointer slows.
/// On release the committed target, the one on show, is what drops, unless the target under the pointer has
/// completed its full dwell. A target never counts on a shorter wait: what was never shown is never committed.
struct OverviewDropTracker: Equatable {
    static let slotMargin: CGFloat = 12
    static let slotMarginShare: CGFloat = 0.2
    static let movementGate: CGFloat = 10
    static let dwell: TimeInterval = 0.09

    struct Candidate: Equatable {
        let placement: OverviewDropPlacement
        let since: TimeInterval
    }

    /// Where the dragged item was when the drag began: landing there changes nothing.
    let origin: OverviewDropPlacement?
    /// The target shown now.
    private(set) var committed: OverviewDropPlacement?
    /// The target under the pointer that is waiting out its dwell.
    private(set) var candidate: Candidate?
    /// Where the pointer was at the last change, until it has moved `movementGate` from there.
    private(set) var gateAnchor: CGPoint?
    /// Whether the desktop tile itself is dragged (it reads every column by halves).
    let draggingTile: Bool

    init(origin: OverviewDropPlacement?, draggingTile: Bool = false) {
        self.origin = origin
        committed = origin
        self.draggingTile = draggingTile
    }

    /// When the waiting candidate is due: the caller samples the pointer again then, even if it has not moved.
    var nextDeadline: TimeInterval? {
        candidate.map { $0.since + Self.dwell }
    }

    /// The slot grown by the sticky margin.
    static func stickyFrame(around slot: CGRect) -> CGRect {
        let margin = max(slotMargin, min(slot.width, slot.height) * slotMarginShare)
        return slot.insetBy(dx: -margin, dy: -margin)
    }

    /// Feeds one pointer sample; returns true when the committed target changed.
    @discardableResult
    mutating func update(pointer: CGPoint, at time: TimeInterval, in scene: OverviewDropScene) -> Bool {
        if let slot = scene.slot, Self.stickyFrame(around: slot).contains(pointer) {
            candidate = nil
            return false
        }
        if let anchor = gateAnchor {
            guard hypot(pointer.x - anchor.x, pointer.y - anchor.y) >= Self.movementGate else {
                candidate = nil
                return false
            }
            gateAnchor = nil
        }
        guard let placement = OverviewDropResolver.placement(at: pointer, in: scene, draggingTile: draggingTile),
              placement != committed
        else {
            candidate = nil
            return false
        }
        guard let waiting = candidate, waiting.placement == placement else {
            candidate = Candidate(placement: placement, since: time)
            return false
        }
        guard time - waiting.since >= Self.dwell else { return false }
        commit(placement, at: pointer)
        return true
    }

    /// The target a release at `pointer` drops on.
    mutating func release(pointer: CGPoint, at time: TimeInterval, in scene: OverviewDropScene) -> OverviewDropPlacement? {
        update(pointer: pointer, at: time, in: scene)
        if let candidate, time - candidate.since >= Self.dwell { return candidate.placement }
        return committed
    }

    /// Shows `placement` from here on, as if it had been adopted at `pointer` (the caller could not show the one it
    /// was given, and falls back).
    mutating func commit(_ placement: OverviewDropPlacement?, at pointer: CGPoint) {
        committed = placement
        candidate = nil
        gateAnchor = pointer
    }
}
