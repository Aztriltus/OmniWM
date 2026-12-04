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
    /// Re-tile all is offered while tiling runs and the strip has a tiled window, and not while Overview is open or
    /// a drag or resize is moving the strip.
    var canRetileAll: Bool {
        !isTilingPaused && !isOverviewOpen() && !niriLayoutHandler.isStripBeingDragged
            && niriLayoutHandler.hasTiledWindows
    }

    func retileAll() {
        guard canRetileAll else { return }
        niriLayoutHandler.retileAll()
    }
}
