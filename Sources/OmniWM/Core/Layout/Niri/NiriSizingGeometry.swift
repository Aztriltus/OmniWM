// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriSizingGeometry: Equatable {
    let workingFrame: CGRect
    let gaps: CGFloat
    let orientation: Monitor.Orientation

    var primarySpan: CGFloat {
        orientation == .horizontal ? workingFrame.width : workingFrame.height
    }

    func proportion(ofPrimarySpan span: CGFloat) -> ProportionalSize {
        .proportion(ofSpan: span, availableSpace: primarySpan, gaps: gaps)
    }
}
