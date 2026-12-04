// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WMController {
    func isOnLandscapeDisplay(_ workspaceId: WorkspaceDescriptor.ID) -> Bool {
        workspaceManager.monitor(for: workspaceId) != nil
    }

    func updateWorkspaceConfig() {
        workspaceManager.applySettings()
        refreshStatusBar()
        syncMonitorsToNiriEngine()
        layoutRefreshController.requestRelayout(reason: .workspaceConfigChanged)
    }

    func updateAppRules() {
        windowRuleEngine.rebuild(rules: settings.effectiveAppRules)
        layoutRefreshController.requestFullRescan(reason: .appRulesChanged)
    }

    func enableNiriLayout() {
        niriLayoutHandler.enableNiriLayout()
    }

    func syncMonitorsToNiriEngine() {
        niriLayoutHandler.syncMonitorsToNiriEngine()
    }

    func updateNiriConfig(
        infiniteLoop: Bool? = nil,
        shrinkToFit: Bool? = nil
    ) {
        niriLayoutHandler.updateNiriConfig(infiniteLoop: infiniteLoop, shrinkToFit: shrinkToFit)
    }

    var niriEngine: NiriLayoutEngine? {
        get { workspaceManager.niriEngine }
        set { workspaceManager.niriEngine = newValue }
    }
}
