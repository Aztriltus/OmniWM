// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// What the engine needs to know about the screen a strip is on.
struct ResolvedNiriSettings: Equatable {
    let centerFocusedColumn: CenterFocusedColumn
    let alwaysCenterSingleColumn: Bool
    let singleWindowFit: SingleWindowFit
    let infiniteLoop: Bool
    var edgeOverscroll: NiriEdgeOverscroll = .disabled
    var edgePeekShare: CGFloat?
    /// The profile of the screen this strip is on.
    var screenProfile = ScreenProfile.defaults(for: .external)

    /// The fixed behaviour with the given screen's profile.
    static func fixed(profile: ScreenProfile) -> ResolvedNiriSettings {
        ResolvedNiriSettings(
            centerFocusedColumn: FixedSettings.centerFocusedColumn,
            alwaysCenterSingleColumn: FixedSettings.alwaysCenterSingleColumn,
            singleWindowFit: FixedSettings.singleWindowFit,
            infiniteLoop: FixedSettings.infiniteLoop,
            edgeOverscroll: FixedSettings.edgeOverscroll,
            edgePeekShare: FixedSettings.edgePeekShare,
            screenProfile: profile
        )
    }
}
