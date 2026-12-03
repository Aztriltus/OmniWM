// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, appearance, menuBar
    case workspaces, layouts, monitors, appRules, overview
    case hotkeys, mouseTrackpad, diagnostics, advanced

    var id: String {
        rawValue
    }

    var displayName: String {
        presentation.title
    }

    var icon: String {
        presentation.icon
    }

    var subtitle: String {
        presentation.subtitle
    }

    private struct Presentation {
        let title: String
        let icon: String
        let subtitle: String

        init(_ title: String, _ icon: String, _ subtitle: String) {
            self.title = title
            self.icon = icon
            self.subtitle = subtitle
        }
    }

    private var presentation: Presentation {
        switch self {
        case .general:
            Presentation(
                String(localized: "General"),
                "gearshape",
                String(localized: "Language, startup, and updates.")
            )
        case .appearance:
            Presentation(
                String(localized: "Appearance"),
                "paintpalette",
                String(localized: "Choose how OmniWM looks and moves.")
            )
        case .menuBar:
            Presentation(
                String(localized: "Menu Bar"),
                "menubar.arrow.up.rectangle",
                String(localized: "Manage OmniWM’s status item and its menu.")
            )
        case .workspaces:
            Presentation(
                String(localized: "Workspaces"),
                "rectangle.3.group",
                String(localized: "Organize workspaces and choose their layouts and home displays.")
            )
        case .layouts:
            Presentation(
                String(localized: "Layouts"),
                "rectangle.split.3x1",
                String(localized: "Tune window spacing, scrolling columns, and split layouts.")
            )
        case .monitors:
            Presentation(
                String(localized: "Displays"),
                "display.2",
                String(localized: "Set display arrangement, routing, and cross-display behavior.")
            )
        case .appRules:
            Presentation(
                String(localized: "App Rules"),
                "app.badge.checkmark",
                String(localized: "Choose how particular apps and windows are managed.")
            )
        case .overview:
            Presentation(
                String(localized: "Overview"),
                "rectangle.grid.2x2",
                String(localized: "Customize the workspace overview and its controls.")
            )
        case .hotkeys:
            Presentation(
                String(localized: "Keyboard Shortcuts"),
                "keyboard",
                String(localized: "Find commands and assign keyboard or mouse shortcuts.")
            )
        case .mouseTrackpad:
            Presentation(
                String(localized: "Mouse & Trackpad"),
                "computermouse",
                String(localized: "Configure gestures, window manipulation, and pointer focus.")
            )
        case .diagnostics:
            Presentation(
                String(localized: "Troubleshooting"),
                "stethoscope",
                String(localized: "Check app health and record a problem or performance capture.")
            )
        case .advanced:
            Presentation(
                String(localized: "Advanced"),
                "slider.horizontal.3",
                String(localized: "Configuration files, scripting, and command-line tools.")
            )
        }
    }
}

enum SettingsSectionGroup: String, CaseIterable, Identifiable {
    case app, desktop, windows, input, support
    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .app: String(localized: "App")
        case .desktop: String(localized: "Desktop")
        case .windows: String(localized: "Windows")
        case .input: String(localized: "Input")
        case .support: String(localized: "Support")
        }
    }

    var sections: [SettingsSection] {
        switch self {
        case .app: [.general, .appearance]
        case .desktop: [.menuBar]
        case .windows: [.workspaces, .layouts, .monitors, .appRules, .overview]
        case .input: [.hotkeys, .mouseTrackpad]
        case .support: [.diagnostics, .advanced]
        }
    }
}
