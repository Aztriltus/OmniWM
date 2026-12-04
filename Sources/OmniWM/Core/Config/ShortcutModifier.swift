// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon

/// The one modifier combination every shortcut uses: a non-empty combination of Control, Option and Command.
/// Never Shift: the move shortcuts add Shift themselves, so a modifier with Shift would make undo and redo the
/// same key and leave the moves with no plain counterpart.
struct ShortcutModifier: Hashable, Sendable {
    let control: Bool
    let option: Bool
    let command: Bool

    static let `default` = ShortcutModifier(validating: [.control, .command])!

    /// Nil for an empty set and for any set holding Shift.
    init?(validating keys: Set<Key>) {
        let control = keys.contains(.control)
        let option = keys.contains(.option)
        let command = keys.contains(.command)
        guard !keys.contains(.shift), control || option || command else { return nil }
        self.control = control
        self.option = option
        self.command = command
    }

    /// The modifiers held in an AppKit event, or nil when they do not make a valid combination.
    init?(eventFlags: NSEvent.ModifierFlags) {
        let flags = eventFlags.intersection(.deviceIndependentFlagsMask)
        var keys: Set<Key> = []
        if flags.contains(.control) { keys.insert(.control) }
        if flags.contains(.option) { keys.insert(.option) }
        if flags.contains(.command) { keys.insert(.command) }
        if flags.contains(.shift) { keys.insert(.shift) }
        self.init(validating: keys)
    }

    enum Key: String, CaseIterable, Sendable {
        case control
        case option
        case shift
        case command

        var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }

        var carbonFlag: UInt32 {
            switch self {
            case .control: UInt32(controlKey)
            case .option: UInt32(optionKey)
            case .shift: UInt32(shiftKey)
            case .command: UInt32(cmdKey)
            }
        }
    }

    /// In the order macOS menus show them: ⌃ ⌥ ⇧ ⌘.
    var keys: [Key] {
        Key.allCases.filter(contains)
    }

    func contains(_ key: Key) -> Bool {
        switch key {
        case .control: control
        case .option: option
        case .shift: false
        case .command: command
        }
    }

    var symbols: String {
        keys.map(\.symbol).joined()
    }

    var carbonFlags: UInt32 {
        keys.reduce(0) { $0 | $1.carbonFlag }
    }
}

extension ShortcutModifier: Codable {
    /// Stored as a list of key names, for example `["control", "command"]`.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let names = try container.decode([String].self)
        let keys = Set(names.compactMap(Key.init(rawValue:)))
        guard keys.count == names.count, let modifier = ShortcutModifier(validating: keys) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a modifier combination")
        }
        self = modifier
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(keys.map(\.rawValue))
    }
}
