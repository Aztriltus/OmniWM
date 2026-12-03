// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMIPC

extension SettingsExport {
    static func defaults() -> SettingsExport {
        SettingsExport(
            hotkeysEnabled: true,
            focus: Focus.defaults(),
            gaps: Gaps.defaults(),
            niri: Niri.defaults(),
            overview: Overview.defaults(),
            hotkeyBindings: HotkeyBindingRegistry.defaults(),
            appRules: BuiltInSettingsDefaults.appRules,
            monitorOrientationSettings: [],
            monitorNiriSettings: [],
            monitorGapSettings: [],
            gestures: Gestures.defaults(),
            statusBar: StatusBar.defaults(),
            statusMenu: StatusMenu.defaults(),
            animationsEnabled: true,
            animationSpeed: 1,
            language: nil,
            tabRailAppIcons: false
        )
    }
}

extension SettingsExport.Focus {
    static func defaults() -> Self {
        Self(
            followsMouse: false,
            edgeNavigationInterval: 1.5,
            raiseOnMouseFocus: false,
            lockModifier: .off,
            moveMouseToFocusedWindow: false
        )
    }
}

extension SettingsExport.Gaps {
    static func defaults() -> Self {
        Self(
            size: 16,
            fullscreenUsesOuterGaps: false,
            outer: SettingsExport.OuterGaps(left: 0, right: 0, top: 0, bottom: 0)
        )
    }
}

extension SettingsExport.Niri {
    static func defaults() -> Self {
        Self(
            visibleContainerCount: 2,
            infiniteLoop: false,
            centerFocusedColumn: .never,
            alwaysCenterSingleColumn: false,
            singleWindowFit: .fullScreen,
            containerPrimarySpanPresets: BuiltInSettingsDefaults.niriContainerPrimarySpanPresets,
            defaultContainerPrimarySpan: 0.5,
            edgeGaps: true,
            resizeStepPercent: BuiltInSettingsDefaults.niriResizeStepPercent,
            moveWindowStacksIntoColumn: true,
            allowOverscroll: false,
            overscrollVisibleStripPercent: 5,
            shrinkToFit: false,
            edgePeekPercent: BuiltInSettingsDefaults.niriEdgePeekPercent,
            fitToVisibleContainerCount: false,
            keepExistingWindowWidth: false,
            keepSizeOnUnstack: false,
            keepSizesOnDisplayMove: false,
            keepSizesOnSettingsChange: false,
            keepStripEndsOnScreen: false
        )
    }
}

extension SettingsExport.Overview {
    static func defaults() -> Self {
        Self(
            enabled: true,
            zoom: 1.0,
            backdrop: SettingsColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 0),
            invertScrollDirection: false,
            mouseScrollSpeed: 1.0
        )
    }
}

extension SettingsExport.Gestures {
    static func defaults() -> Self {
        Self(
            scrollEnabled: true,
            scrollSensitivity: 5.0,
            scrollModifierKey: .optionShift,
            fingerCount: .three,
            invertDirection: true,
            trackpadScrollStyle: .snap,
            mouseWheelSensitivity: 1.0
        )
    }
}

extension SettingsExport.StatusBar {
    static func defaults() -> Self {
        Self(
            showAppNames: false
        )
    }
}
