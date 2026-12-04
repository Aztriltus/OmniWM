// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

extension ViewportState {
    static func visibilityCorrection(from offset: CGFloat, to target: CGFloat, scale: CGFloat) -> CGFloat? {
        abs(target - offset) <= 1 / max(scale, 1) ? nil : target
    }
}
