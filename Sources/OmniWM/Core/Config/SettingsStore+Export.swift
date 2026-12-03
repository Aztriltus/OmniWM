// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension SettingsStore {
    func toExport() -> SettingsExport {
        SettingsExport(
            hotkeysEnabled: hotkeysEnabled,
            focus: focus.export(),
            gaps: gaps.export(),
            niri: niri.export(),
            borders: borders.export(),
            overview: overview.export(),
            keyboardModes: keyboardModes.export(),
            hotkeyBindings: hotkeyBindings,
            systemHyperTrigger: systemHyperTrigger,
            hyperKeyModifiers: hyperKeyModifiers,
            scratchpads: SettingsExport.Scratchpads(labels: scratchpadLabels),
            appRules: appRules,
            monitorOrientationSettings: monitors.orientationOverrides,
            monitorNiriSettings: niri.monitorOverrides,
            dwindle: dwindle.export(),
            monitorDwindleSettings: dwindle.monitorOverrides,
            monitorGapSettings: gaps.monitorOverrides.filter(\.hasOverrides),
            gestures: gestures.export(),
            statusBar: statusBar.export(),
            statusMenu: statusMenu.export(),
            animationsEnabled: animationsEnabled,
            animationSpeed: animationSpeed,
            showSecureInputExplanation: showSecureInputExplanation,
            language: language,
            tabRailAppIcons: tabRailAppIcons
        )
    }

    func applyServiceSettings(_ export: SettingsExport) {
        gestures.apply(export.gestures)
        statusBar.apply(export.statusBar)
        statusMenu.apply(export.statusMenu)
        animationsEnabled = export.animationsEnabled
        animationSpeed = export.animationSpeed
        showSecureInputExplanation = export.showSecureInputExplanation
        language = export.language


        tabRailAppIcons = export.tabRailAppIcons
    }
}
