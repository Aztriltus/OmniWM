// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// The standard rubber band: past an edge, motion is resisted more the further it goes, approaching `dimension`.
enum RubberBand {
    static let coefficient = 0.55

    /// How far past an edge an excess of `excess` is drawn.
    static func resist(_ excess: Double, dimension: Double) -> Double {
        guard excess > 0, dimension > 0 else { return 0 }
        return excess * dimension * coefficient / (dimension + coefficient * excess)
    }

    /// The excess that `resist` draws `stretch` past the edge.
    static func unresist(_ stretch: Double, dimension: Double) -> Double {
        guard stretch > 0, dimension > 0 else { return 0 }
        let bounded = min(stretch, dimension - 1e-9)
        return bounded * dimension / (coefficient * (dimension - bounded))
    }

    /// `value` inside `range` unchanged; beyond it, resisted.
    static func band(_ value: Double, within range: ClosedRange<Double>, dimension: Double) -> Double {
        if value < range.lowerBound { return range.lowerBound - resist(range.lowerBound - value, dimension: dimension) }
        if value > range.upperBound { return range.upperBound + resist(value - range.upperBound, dimension: dimension) }
        return value
    }

    /// The value that `band` draws at `drawn`.
    static func unband(_ drawn: Double, within range: ClosedRange<Double>, dimension: Double) -> Double {
        if drawn < range.lowerBound {
            return range.lowerBound - unresist(range.lowerBound - drawn, dimension: dimension)
        }
        if drawn > range.upperBound {
            return range.upperBound + unresist(drawn - range.upperBound, dimension: dimension)
        }
        return drawn
    }
}
