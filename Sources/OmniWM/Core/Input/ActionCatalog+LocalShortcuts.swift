// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation

enum OverviewShortcut: Hashable, CaseIterable {
    case nextSelection, previousSelection, closeSelection
}

extension ActionCatalog {
    static func appendLocalShortcutBindings(_ specs: inout [ActionSpec]) {
        let command = UInt32(cmdKey)
        let shift = UInt32(shiftKey)
        appendOverview(.nextSelection, "nextSelection", key: kVK_Tab)
        appendOverview(.previousSelection, "previousSelection", key: kVK_Tab, modifiers: shift)
        appendOverview(.closeSelection, "closeSelection", key: kVK_ANSI_W, modifiers: command)

        func appendOverview(_ shortcut: OverviewShortcut, _ id: String, key: Int, modifiers: UInt32 = 0) {
            specs.append(action(
                id: "overview.\(id)", command: .overviewShortcut(shortcut), category: .overview,
                binding: KeyBinding(keyCode: UInt32(key), modifiers: modifiers)
            ))
        }
    }
}

extension OverviewShortcut {
    var title: LocalizedStringResource {
        switch self {
        case .nextSelection: LocalizedStringResource("Next selection", bundle: .omniWM)
        case .previousSelection: LocalizedStringResource("Previous selection", bundle: .omniWM)
        case .closeSelection: LocalizedStringResource("Close selected window", bundle: .omniWM)
        }
    }
}
