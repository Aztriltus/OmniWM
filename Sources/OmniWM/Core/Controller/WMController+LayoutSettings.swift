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

    func enableNiriLayout(
        centerFocusedColumn: CenterFocusedColumn = .never,
        alwaysCenterSingleColumn: Bool = false
    ) {
        niriLayoutHandler.enableNiriLayout(
            centerFocusedColumn: centerFocusedColumn,
            alwaysCenterSingleColumn: alwaysCenterSingleColumn
        )
    }

    func syncMonitorsToNiriEngine() {
        niriLayoutHandler.syncMonitorsToNiriEngine()
    }

    func updateNiriConfig(
        infiniteLoop: Bool? = nil,
        centerFocusedColumn: CenterFocusedColumn? = nil,
        alwaysCenterSingleColumn: Bool? = nil,
        singleWindowFit: SingleWindowFit? = nil,
        edgeOverscroll: NiriEdgeOverscroll? = nil,
        shrinkToFit: Bool? = nil,
        edgePeekShare: CGFloat?? = nil
    ) {
        niriLayoutHandler.updateNiriConfig(
            infiniteLoop: infiniteLoop,
            centerFocusedColumn: centerFocusedColumn,
            alwaysCenterSingleColumn: alwaysCenterSingleColumn,
            singleWindowFit: singleWindowFit,
            edgeOverscroll: edgeOverscroll,
            shrinkToFit: shrinkToFit,
            edgePeekShare: edgePeekShare
        )
    }

    var niriEngine: NiriLayoutEngine? {
        get { workspaceManager.niriEngine }
        set { workspaceManager.niriEngine = newValue }
    }
}
