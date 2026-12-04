// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import CoreText
import Foundation

enum OverviewRenderStyle {
    enum Colors {
        static let windowBackground = CGColor(red: 0.15, green: 0.15, blue: 0.18, alpha: 1.0)
        static let windowDimmed = CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.7)
        static let closeButtonBackground = CGColor(red: 0.9, green: 0.3, blue: 0.3, alpha: 0.9)
        static let closeButtonHover = CGColor(red: 1.0, green: 0.4, blue: 0.4, alpha: 1.0)
        static let closeButtonX = CGColor(gray: 1.0, alpha: 1.0)
        static let searchBarBackground = CGColor(red: 0.12, green: 0.12, blue: 0.15, alpha: 0.95)
        static let searchBarBorder = CGColor(red: 0.25, green: 0.25, blue: 0.3, alpha: 1.0)
        static let textWhite = CGColor(gray: 1.0, alpha: 1.0)
        static let textGray = CGColor(gray: 0.7, alpha: 1.0)
        static let textDimmed = CGColor(gray: 0.4, alpha: 1.0)
        static let workspaceLabelActive = CGColor(red: 0.3, green: 0.7, blue: 1.0, alpha: 1.0)
        static let workspaceLabelInactive = CGColor(gray: 0.6, alpha: 1.0)
        static let desktopTileFill = CGColor(gray: 1, alpha: 0.05)
        static let desktopTileBorder = CGColor(gray: 1, alpha: 0.22)
        static let tabStripBackground = CGColor(gray: 0.05, alpha: 0.72)
        /// Behind the picture (its letterbox, or the whole card before a picture arrives): opaque, so the wallpaper
        /// never shows through a card.
        static let cardBackground = CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1)
        /// The scrim over a resting card's picture, under its app icon; its strength is `OverviewCardEmphasis`'s.
        static let cardScrim = CGColor(gray: 0, alpha: 1)
    }

    enum Metrics {
        static let windowCornerRadius: CGFloat = 10
        static let windowBorderWidth: CGFloat = 1.5
        static let selectedBorderWidth: CGFloat = 3
        static let closeButtonSize: CGFloat = 20
        static let closeButtonPadding: CGFloat = 6
        static let thumbnailInset: CGFloat = 1
        static let searchBarCornerRadius: CGFloat = 10
        static let searchBarBorderWidth: CGFloat = 1.5
        static let columnCornerRadius: CGFloat = 12
    }
}
