// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// What the engine needs to know about the screen a strip is on.
struct ResolvedNiriSettings: Equatable {
    let infiniteLoop: Bool
    /// The profile of the screen this strip is on.
    var screenProfile = ScreenProfile.defaults(for: .external)

    /// The fixed behaviour with the given screen's profile.
    static func fixed(profile: ScreenProfile) -> ResolvedNiriSettings {
        ResolvedNiriSettings(infiniteLoop: FixedSettings.infiniteLoop, screenProfile: profile)
    }
}
