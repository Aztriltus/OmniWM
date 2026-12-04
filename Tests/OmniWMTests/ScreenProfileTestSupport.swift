// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM

extension ScreenProfile {
    /// A screen that divides into `divisions`, opening new columns at `opening` (or the nearest width).
    static func testing(_ divisions: [Int], opening: ScreenFraction? = nil) -> ScreenProfile {
        ScreenProfile(kind: .external, divisions: .normalized(divisions), openingWidth: opening)
    }

    /// The old engine default of 1 / `count` opening widths.
    static func opening(visibleColumns count: Int) -> ScreenProfile {
        testing([2, 3, 4], opening: ScreenFraction(1, max(1, min(4, count))))
    }
}

extension SettingsStore {
    /// Gives every kind of screen the same divisions and opening width, so a test does not depend on
    /// how its display classifies.
    func useEverywhere(_ profile: ScreenProfile) {
        for kind in ScreenKind.allCases {
            setProfile(ScreenProfile(kind: kind, divisions: profile.divisions, openingWidth: profile.openingWidth))
        }
    }
}
