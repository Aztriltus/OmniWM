// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// How a card shows its window. Pure, so the states are testable.
///
/// At rest a card is its window's picture, fully opaque, darkened by a black scrim so the app's icon, large in the
/// middle, reads over bright and dark windows alike. The card under the pointer, the selected one and the one being
/// dragged lose the scrim (the picture at full brightness), the icon shrinks away, and the title appears under it.
enum OverviewCardEmphasis: Equatable {
    case resting
    case active

    /// The black scrim's opacity over a resting card's picture. 0.45 keeps a white page recognisable while a large
    /// icon still stands out from it; over a dark window the icon's own shadow carries it.
    static let restingScrimOpacity: Float = 0.45
    /// The icon's side as a share of the card's shorter side, and its bounds in points.
    static let iconShare: CGFloat = 0.35
    static let iconSideRange: ClosedRange<CGFloat> = 32 ... 128
    /// How small the icon gets as it fades out on an active card.
    static let activeIconScale: CGFloat = 0.6
    /// The spring between the two states, in seconds.
    static let response = 0.22

    static func of(
        _ handle: WindowHandle,
        hovered: WindowHandle?,
        selected: WindowHandle?,
        dragged: WindowHandle?
    ) -> OverviewCardEmphasis {
        handle == hovered || handle == selected || handle == dragged ? .active : .resting
    }

    struct Appearance: Equatable {
        /// The black scrim over the picture (the picture itself is always opaque).
        let scrimOpacity: Float
        let iconOpacity: Float
        let iconScale: CGFloat
        let titleOpacity: Float
    }

    /// What the card shows at zoom `progress` (0 on the window, 1 in Overview). On the window everything looks like
    /// the window itself, so nothing pops as the zoom begins.
    func appearance(progress: Double) -> Appearance {
        let progress = Float(min(1, max(0, progress)))
        switch self {
        case .resting:
            return Appearance(
                scrimOpacity: Self.restingScrimOpacity * progress,
                iconOpacity: progress,
                iconScale: 1,
                titleOpacity: 0
            )
        case .active:
            return Appearance(scrimOpacity: 0, iconOpacity: 0, iconScale: Self.activeIconScale, titleOpacity: progress)
        }
    }

    /// The icon's side on a card of `size`.
    static func iconSide(for size: CGSize) -> CGFloat {
        let shorter = max(0, min(size.width, size.height))
        return min(iconSideRange.upperBound, max(iconSideRange.lowerBound, (shorter * iconShare).rounded()))
    }
}
