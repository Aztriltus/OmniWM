// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import CoreText
import Foundation

struct OverviewRenderPalette {
    private struct Components: Sendable {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double
    }

    private static let backdropDefault = Components(red: 0.05, green: 0.05, blue: 0.08, alpha: 0)
    private static let normalBorderDefault = Components(red: 1, green: 1, blue: 1, alpha: 0)
    private static let hoveredBorderDefault = Components(red: 1, green: 1, blue: 1, alpha: 0.28)

    static let `default` = OverviewRenderPalette(
        backdrop: cgColor(backdropDefault),
        normalBorder: cgColor(normalBorderDefault),
        hoveredBorder: cgColor(hoveredBorderDefault),
        selectedBorder: accentColor()
    )

    let backdrop: CGColor
    let normalBorder: CGColor
    let hoveredBorder: CGColor
    let selectedBorder: CGColor

    init(backdropColor: SettingsColor) {
        backdrop = Self.cgColor(backdropColor, fallback: Self.backdropDefault)
        normalBorder = Self.cgColor(Self.normalBorderDefault)
        hoveredBorder = Self.cgColor(Self.hoveredBorderDefault)
        selectedBorder = Self.accentColor()
    }

    /// The system accent colour, so the selection ring matches the rest of macOS.
    private static func accentColor() -> CGColor {
        NSColor.controlAccentColor.usingColorSpace(.sRGB)?.cgColor ?? NSColor.controlAccentColor.cgColor
    }

    private init(
        backdrop: CGColor,
        normalBorder: CGColor,
        hoveredBorder: CGColor,
        selectedBorder: CGColor
    ) {
        self.backdrop = backdrop
        self.normalBorder = normalBorder
        self.hoveredBorder = hoveredBorder
        self.selectedBorder = selectedBorder
    }

    private static func cgColor(_ color: SettingsColor, fallback: Components) -> CGColor {
        CGColor(
            red: component(color.red, fallback: fallback.red),
            green: component(color.green, fallback: fallback.green),
            blue: component(color.blue, fallback: fallback.blue),
            alpha: component(color.alpha, fallback: fallback.alpha)
        )
    }

    private static func cgColor(_ components: Components) -> CGColor {
        CGColor(
            red: CGFloat(components.red),
            green: CGFloat(components.green),
            blue: CGFloat(components.blue),
            alpha: CGFloat(components.alpha)
        )
    }

    private static func component(_ value: Double, fallback: Double) -> CGFloat {
        guard value.isFinite else { return CGFloat(fallback) }
        return CGFloat(min(max(value, 0), 1))
    }
}
