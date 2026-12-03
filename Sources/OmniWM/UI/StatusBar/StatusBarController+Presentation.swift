// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension StatusBarController {
    static let statusIconPointSize: CGFloat = 18

    static func statusButtonTitle(
        focusedAppName: String?,
        modeTitle: String? = nil
    ) -> String {
        var title = ""
        if let focusedAppName, !focusedAppName.isEmpty {
            title += " \(truncatedStatusBarAppName(focusedAppName))"
        }
        if let modeTitle {
            title = " \(modeTitle)" + (title.isEmpty ? "" : " \u{00B7}" + title)
        }
        return title
    }

    nonisolated static func statusButtonAccessibilityValue(
        focusedAppName: String?,
        isRecording: Bool,
        isSecureInputActive: Bool
    ) -> String {
        var components: [String] = []
        if isRecording {
            components.append(String(localized: "Recording diagnostics"))
        }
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
