// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WMController {
    /// Applies the fixed behaviour and the user's settings, then starts tiling.
    func applySettings(startServices: Bool = true) {
        motionPolicy.userAnimationsEnabled = FixedSettings.animationsEnabled
        motionPolicy.animationSpeed = AnimationSpeed.normalized(FixedSettings.animationSpeed)
        workspaceManager.setGaps(to: Double(FixedSettings.innerGap))
        if niriEngine == nil {
            enableNiriLayout(
                centerFocusedColumn: FixedSettings.centerFocusedColumn,
                alwaysCenterSingleColumn: FixedSettings.alwaysCenterSingleColumn
            )
        }
        updateNiriConfig(
            infiniteLoop: FixedSettings.infiniteLoop,
            centerFocusedColumn: FixedSettings.centerFocusedColumn,
            alwaysCenterSingleColumn: FixedSettings.alwaysCenterSingleColumn,
            singleWindowFit: FixedSettings.singleWindowFit,
            edgeOverscroll: FixedSettings.edgeOverscroll,
            shrinkToFit: FixedSettings.shrinkToFit,
            edgePeekShare: FixedSettings.edgePeekShare
        )
        niriLayoutHandler.updateNiriStripPolicies(FixedSettings.stripPolicies)
        updateWorkspaceConfig()
        updateAppRules()
        hotkeys.setModifier(settings.shortcutModifier)
        settings.onChange = { [weak self] change in
            self?.settingsDidChange(change)
        }
        if startServices {
            setEnabled(true)
        }
        refreshStatusBar()
    }

    private func settingsDidChange(_ change: SettingsStore.Change) {
        switch change {
        case .shortcutModifier:
            hotkeys.setModifier(settings.shortcutModifier)
        case .screens:
            applyScreenProfiles()
        case .floatingApps:
            updateAppRules()
        }
        refreshStatusBar()
    }

    /// Pushes each screen's divisions and opening width to the engine and settles every column
    /// on a width its screen still allows.
    func applyScreenProfiles() {
        guard let engine = niriEngine else { return }
        let widthsBefore = engine.offeredWidthsByWorkspace()
        niriLayoutHandler.refreshResolvedMonitorSettings()
        niriLayoutHandler.snapColumnsToScreenWidths()
        // Undo and redo steps hold widths the screen may no longer offer.
        workspaceManager.withEngineMutationScope {
            engine.clearLayoutHistoryWhereWidthsChanged(from: widthsBefore)
        }
        layoutRefreshController.requestRelayout(reason: .monitorSettingsChanged)
    }

    var tabRailStyle: TabRailStyle {
        TabRailStyle(appIcons: FixedSettings.tabRailAppIcons)
    }

    static var effectiveAppearanceUsesDarkAqua: Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    var edgePeekShare: CGFloat? {
        FixedSettings.edgePeekShare
    }

    var niriStripPolicies: NiriStripPolicies {
        FixedSettings.stripPolicies
    }

    /// Tiling is on: windows are managed and shortcuts and gestures work.
    var isTilingPaused: Bool {
        !desiredEnabled
    }

    /// Pausing leaves every window where it is and turns shortcuts and gestures off; resuming
    /// takes the windows back and tiles them again.
    func setTilingPaused(_ paused: Bool) {
        guard paused != isTilingPaused else { return }
        setEnabled(!paused)
        refreshStatusBar()
    }
}
