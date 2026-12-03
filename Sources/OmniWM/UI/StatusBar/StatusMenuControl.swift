// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Observation
import SwiftUI

enum StatusMenuControlPreview: Equatable {
    case focusMouse
    case mouseToFocused
}

enum StatusMenuControl: String, CaseIterable, Identifiable {
    case focusFollowsMouse
    case moveMouseToFocusedWindow

    var id: String {
        rawValue
    }

    var icon: String {
        switch self {
        case .focusFollowsMouse:
            "cursorarrow.motionlines"
        case .moveMouseToFocusedWindow:
            "arrow.up.left.and.down.right.magnifyingglass"
        }
    }

    var label: String {
        switch self {
        case .focusFollowsMouse:
            String(localized: "Focus Mouse")
        case .moveMouseToFocusedWindow:
            String(localized: "Mouse to Focused")
        }
    }

    var accessibilityName: String {
        switch self {
        case .focusFollowsMouse:
            String(localized: "Focus Follows Mouse")
        case .moveMouseToFocusedWindow:
            String(localized: "Mouse to Focused")
        }
    }

    var explanation: String {
        String(localized: explanationResource)
    }

    private var explanationResource: LocalizedStringResource {
        switch self {
        case .focusFollowsMouse:
            "Focuses a managed window when the pointer enters it—no click needed. Choose whether OmniWM explicitly raises it in Settings, or hold Focus Lock to cross windows without changing focus."
        case .moveMouseToFocusedWindow:
            "Moves the pointer into a window after OmniWM navigation changes focus. It stays put if already inside or the pointer caused the focus."
        }
    }

    var preview: StatusMenuControlPreview {
        switch self {
        case .focusFollowsMouse:
            .focusMouse
        case .moveMouseToFocusedWindow:
            .mouseToFocused
        }
    }
}

struct ToggleTileSpec: Identifiable {
    let control: StatusMenuControl
    let isOn: Binding<Bool>

    var id: String {
        control.id
    }
}
