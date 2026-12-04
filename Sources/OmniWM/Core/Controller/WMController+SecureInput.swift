// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension WMController {
    /// Another app has Secure Input on, so macOS may hold back some shortcuts.
    var isSecureInputIndicated: Bool {
        hotkeysEnabled && secureInputMonitor.isSecureInputActive
    }

    func refreshHotkeyPresentation() {
        refreshSecureInputPresentation()
    }

    func refreshSecureInputPresentation() {
        refreshStatusBar()
    }
}
