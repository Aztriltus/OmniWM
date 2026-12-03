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
