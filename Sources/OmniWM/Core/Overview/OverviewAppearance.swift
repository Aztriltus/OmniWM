// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

struct OverviewAppearance: Equatable {
    let backdrop: SettingsColor

    @MainActor
    init(settings: SettingsStore) {
        backdrop = settings.overview.backdropColor
    }

    var renderPalette: OverviewRenderPalette {
        OverviewRenderPalette(backdropColor: backdrop)
    }
}

@MainActor
struct OverviewPresentation {
    private(set) var configuredScale: CGFloat
    private var appearance: OverviewAppearance
    private(set) var renderPalette: OverviewRenderPalette

    init(settings: SettingsStore) {
        appearance = OverviewAppearance(settings: settings)
        configuredScale = OverviewLayoutCalculator.clampedScale(CGFloat(settings.overview.zoom))
        renderPalette = appearance.renderPalette
    }

    mutating func update(settings: SettingsStore) -> (scaleChanged: Bool, appearanceChanged: Bool) {
        let nextConfiguredScale = OverviewLayoutCalculator.clampedScale(CGFloat(settings.overview.zoom))
        let nextAppearance = OverviewAppearance(settings: settings)
        let scaleChanged = abs(nextConfiguredScale - configuredScale) > OverviewViewportProjection.zoomEpsilon
        let appearanceChanged = nextAppearance != appearance
        configuredScale = nextConfiguredScale
        if appearanceChanged {
            appearance = nextAppearance
            renderPalette = nextAppearance.renderPalette
        }
        return (scaleChanged, appearanceChanged)
    }
}
