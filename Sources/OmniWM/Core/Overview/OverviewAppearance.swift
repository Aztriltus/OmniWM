// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

struct OverviewAppearance: Equatable {
    let backdrop: SettingsColor

    init() {
        backdrop = FixedSettings.overviewBackdrop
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

    /// `zoom` is the zoom Overview was last closed at, kept while ZmniWM runs.
    init(zoom: Double) {
        appearance = OverviewAppearance()
        configuredScale = OverviewLayoutCalculator.clampedScale(CGFloat(zoom))
        renderPalette = appearance.renderPalette
    }

    mutating func update(zoom: Double) -> (scaleChanged: Bool, appearanceChanged: Bool) {
        let nextConfiguredScale = OverviewLayoutCalculator.clampedScale(CGFloat(zoom))
        let nextAppearance = OverviewAppearance()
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
