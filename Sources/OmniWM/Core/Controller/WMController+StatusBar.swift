// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension WMController {
    func refreshStatusBar() {
        statusBarController?.refreshStatusItem()
    }

    var statusBarRefreshIsEnabled: Bool {
        statusBarController != nil && settings.statusBar.enabled && settings.statusBar.showAppNames
    }

    func activeStatusBarSummary() -> StatusBarSummary? {
        guard let monitor = monitorForInteraction(),
              let workspace = workspaceManager.activeWorkspace(on: monitor.id)
        else {
            return nil
        }

        let focusedAppName: String? = if let focusedToken = workspaceManager.selectedManagedToken,
                                         workspaceManager.workspace(for: focusedToken) == workspace.id
        {
            resolvedAppInfo(for: focusedToken.pid)?.name
        } else {
            nil
        }

        return StatusBarSummary(focusedAppName: focusedAppName)
    }
}

extension WMController {
    var hasNiriColumnSummaryConsumers: Bool {
        scriptLayoutObserver != nil
    }
}
