// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension WMController {
    func refreshStatusBar() {
        statusBarController?.refreshStatusItem()
    }

    /// The kind of screen being tiled, for the menu.
    var activeScreenKind: ScreenKind {
        (monitorForInteraction() ?? workspaceManager.monitors.first)?.screenKind ?? .laptop
    }
}

extension WMController {
    /// Re-tile all is offered while tiling runs and the strip has a tiled window.
    var canRetileAll: Bool {
        !isTilingPaused && niriLayoutHandler.hasTiledWindows
    }

    func retileAll() {
        guard canRetileAll else { return }
        niriLayoutHandler.retileAll()
    }
}
