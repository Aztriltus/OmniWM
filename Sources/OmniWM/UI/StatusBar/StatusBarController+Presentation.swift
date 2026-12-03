// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension StatusBarController {
    static let statusIconPointSize: CGFloat = 18

    static func statusButtonTitle(focusedAppName: String?) -> String {
        guard let focusedAppName, !focusedAppName.isEmpty else { return "" }
        return " \(truncatedStatusBarAppName(focusedAppName))"
    }

    nonisolated static func statusButtonAccessibilityValue(
        focusedAppName: String?,
        isSecureInputActive: Bool
    ) -> String {
        var components: [String] = []
        if isSecureInputActive {
            components.append(String(localized: "Secure Input is on"))
        }
        if let focusedAppName, !focusedAppName.isEmpty {
            components.append(String(localized: "Focused app \(focusedAppName)"))
        }
        return components.isEmpty ? String(localized: "Window manager controls") : components
            .joined(separator: String(localized: ", "))
    }
}
