// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct StatusMenuControlPreviewPhase: Equatable {
    static let cycleDuration: TimeInterval = 2.4
    static let staticEnd = StatusMenuControlPreviewPhase(progress: 1)

    let progress: CGFloat

    init(progress: CGFloat) {
        self.progress = min(max(progress, 0), 1)
    }

    init(timeInterval: TimeInterval) {
        let cyclePosition = timeInterval / Self.cycleDuration
        let cycle = cyclePosition - floor(cyclePosition)
        let rawProgress = min(max((cycle - 0.14) / 0.58, 0), 1)
        progress = CGFloat(rawProgress * rawProgress * (3 - 2 * rawProgress))
    }
}
