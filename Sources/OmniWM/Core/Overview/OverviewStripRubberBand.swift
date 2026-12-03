// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// The resistance felt when Overview is panned past either end of the strip. The pull is stretched with the same
/// curve as the Overview zoom (`OverviewNativeTransition.rubberBand`), so both feel alike.
enum OverviewStripRubberBand {
    struct Step: Equatable {
        /// How far the strip really moved inside its range.
        var pan: CGFloat
        /// How far it is now held past an end, signed like the pan: positive past the far end, negative past the near end.
        var overshoot: CGFloat
    }

    /// Applies a pan of `delta` to a strip that is `overshoot` past an end, with `range` the pan still available.
    /// A pull past an end is resisted; a pull back first unwinds the stretch and only then moves the strip.
    static func step(delta: CGFloat, overshoot: CGFloat, range: ClosedRange<CGFloat>, span: CGFloat) -> Step {
        guard delta.isFinite, overshoot.isFinite, span > 0 else { return Step(pan: 0, overshoot: overshoot) }
        var remaining = delta
        let held = Self.stretch(forOvershoot: overshoot, span: span)
        if held != 0 {
            let total = held + remaining
            if total * held > 0 {
                return Step(pan: 0, overshoot: Self.overshoot(forStretch: total, span: span))
            }
            remaining = total
        }
        let pan = min(max(remaining, range.lowerBound), range.upperBound)
        return Step(pan: pan, overshoot: Self.overshoot(forStretch: remaining - pan, span: span))
    }

    /// How far the strip is shown past an end when the fingers have pulled `pulled` points beyond it.
    static func overshoot(forStretch pulled: CGFloat, span: CGFloat) -> CGFloat {
        guard span > 0, pulled != 0 else { return 0 }
        let shown = CGFloat(OverviewNativeTransition.rubberBand(1 + Double(abs(pulled) / span)) - 1) * span
        return pulled < 0 ? -shown : shown
    }

    /// How far the fingers have pulled beyond the end to show `shown` points of overshoot.
    static func stretch(forOvershoot shown: CGFloat, span: CGFloat) -> CGFloat {
        guard span > 0, shown != 0 else { return 0 }
        let pulled = CGFloat(OverviewNativeTransition.rubberBandInverse(1 + Double(abs(shown) / span)) - 1) * span
        return shown < 0 ? -pulled : pulled
    }
}
