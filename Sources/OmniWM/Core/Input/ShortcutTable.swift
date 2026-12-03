// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon

/// The thirteen global shortcuts. Each one is the user's shortcut modifier plus a fixed key.
enum ShortcutAction: String, CaseIterable, Hashable, Sendable {
    case moveLeft
    case moveRight
    case moveUp
    case moveDown
    case wider
    case narrower
    case fullWidth
    case fullscreen
    case tabs
    case float
    case overview
    case undo
    case redo
}

struct Shortcut: Hashable, Sendable {
    let action: ShortcutAction
    /// Carbon virtual key code.
    let keyCode: UInt32
    /// Shift is held as well as the shortcut modifier.
    let addsShift: Bool
    /// What the key cap shows, without modifiers.
    let keyLabel: String
    /// Two or three words for the settings list.
    let label: String

    /// The full key combination with `modifier`, as Carbon flags.
    func carbonModifiers(with modifier: ShortcutModifier) -> UInt32 {
        modifier.carbonFlags | (addsShift ? UInt32(shiftKey) : 0)
    }

    /// The combination as symbols, for example ⌃⇧⌘←.
    func display(with modifier: ShortcutModifier) -> String {
        let keys = ShortcutModifier.Key.allCases.filter { key in
            modifier.contains(key) || (key == .shift && addsShift)
        }
        return keys.map(\.symbol).joined() + keyLabel
    }
}

enum ShortcutTable {
    static let all: [Shortcut] = [
        Shortcut(action: .moveLeft, keyCode: UInt32(kVK_LeftArrow), addsShift: true, keyLabel: "←", label: "Move left"),
        Shortcut(action: .moveRight, keyCode: UInt32(kVK_RightArrow), addsShift: true, keyLabel: "→", label: "Move right"),
        Shortcut(action: .moveUp, keyCode: UInt32(kVK_UpArrow), addsShift: true, keyLabel: "↑", label: "Move up"),
        Shortcut(action: .moveDown, keyCode: UInt32(kVK_DownArrow), addsShift: true, keyLabel: "↓", label: "Move down"),
        Shortcut(action: .wider, keyCode: UInt32(kVK_ANSI_Equal), addsShift: false, keyLabel: "=", label: "Wider"),
        Shortcut(action: .narrower, keyCode: UInt32(kVK_ANSI_Minus), addsShift: false, keyLabel: "-", label: "Narrower"),
        Shortcut(action: .fullWidth, keyCode: UInt32(kVK_Return), addsShift: false, keyLabel: "↩", label: "Full width"),
        Shortcut(action: .fullscreen, keyCode: UInt32(kVK_ANSI_F), addsShift: false, keyLabel: "F", label: "Fullscreen"),
        Shortcut(action: .tabs, keyCode: UInt32(kVK_ANSI_T), addsShift: false, keyLabel: "T", label: "Tabs"),
        Shortcut(action: .float, keyCode: UInt32(kVK_ANSI_G), addsShift: false, keyLabel: "G", label: "Float or tile"),
        Shortcut(action: .overview, keyCode: UInt32(kVK_ANSI_O), addsShift: false, keyLabel: "O", label: "Overview"),
        Shortcut(action: .undo, keyCode: UInt32(kVK_ANSI_Z), addsShift: false, keyLabel: "Z", label: "Undo"),
        Shortcut(action: .redo, keyCode: UInt32(kVK_ANSI_Z), addsShift: true, keyLabel: "Z", label: "Redo")
    ]

    static func shortcut(for action: ShortcutAction) -> Shortcut {
        all.first { $0.action == action }!
    }
}
