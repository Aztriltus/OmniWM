// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon

struct PresentationShortcuts: Equatable {
    static let defaults = Self(bindings: HotkeyBindingRegistry.defaults())

    private let byCommand: [HotkeyCommand: [KeyBinding]]
    private let overviewMap: [KeyBinding: HotkeyCommand]
    private let labels: [HotkeyCommand: String]
    private let ambiguousCommands: Set<HotkeyCommand>
    private let overviewToggleChords: [KeyBinding]
    let overviewChords: [KeyBinding]

    init(
        bindings: [HotkeyBinding],
        layout: [UInt16: UInt16] = [:],
        overviewToggleChords: [KeyBinding] = []
    ) {
        let layout = layout.mapValues(KeyboardLayoutKeyCode.lowercased)
        let rows = bindings.compactMap { row -> (HotkeyCommand, [KeyBinding])? in
            guard row.command.isPresentationLocal else { return nil }
            return (row.command, Self.resolvedChords(for: row, layout: layout))
        }
        byCommand = Dictionary(rows, uniquingKeysWith: { first, _ in first })
        self.overviewToggleChords = overviewToggleChords
        let defaultCommands = Set(bindings.lazy.filter { $0.binding == .presentationDefault }.map(\.command))

        var ambiguousCommands: Set<HotkeyCommand> = []
        let map = Self.activeMap(
            rows: rows, overviewToggleChords: overviewToggleChords, ambiguousCommands: &ambiguousCommands
        )
        overviewMap = map
        self.ambiguousCommands = ambiguousCommands
        var configuredLabels: [HotkeyCommand: String] = [:]
        for (command, chords) in rows {
            let letter = defaultCommands.contains(command) ? Self.layoutLetter(for: command) : nil
            if let first = chords.first {
                configuredLabels[command] = Self.label(for: first, letter: letter)
            }
        }
        labels = configuredLabels
        var overview = Set(map.keys)
        overviewChords = rows.flatMap(\.1).filter { overview.remove($0) != nil }
    }

    private static func activeMap(
        rows: [(HotkeyCommand, [KeyBinding])],
        overviewToggleChords: [KeyBinding], ambiguousCommands: inout Set<HotkeyCommand>
    ) -> [KeyBinding: HotkeyCommand] {
        var map: [KeyBinding: HotkeyCommand] = [:]
        var ambiguous: Set<KeyBinding> = []
        for (command, chords) in rows {
            for chord in chords {
                if overviewToggleChords.contains(where: chord.conflicts(with:)) { continue }
                if let other = map.updateValue(command, forKey: chord), other != command {
                    ambiguous.insert(chord)
                    ambiguousCommands.insert(other)
                    ambiguousCommands.insert(command)
                }
            }
        }
        for chord in ambiguous { map.removeValue(forKey: chord) }
        return map
    }

    func overviewAction(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> OverviewShortcut? {
        let chord = Self.eventChord(keyCode: keyCode, modifiers: modifiers)
        guard case let .overviewShortcut(action)? = overviewMap[chord]
        else { return nil }
        return action
    }

    private static func eventChord(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> KeyBinding {
        let mask = ModifierFlagMask.carbonModifiers(independent: UInt64(modifiers.rawValue))
        return KeyBinding(keyCode: UInt32(keyCode), modifiers: mask)
    }
}

extension PresentationShortcuts {
    func label(for command: HotkeyCommand) -> String {
        labels[command] ?? ""
    }

    private static func label(for chord: KeyBinding, letter: Unicode.Scalar?) -> String {
        guard let letter, ![UInt32(kVK_Return), UInt32(kVK_ANSI_KeypadEnter)].contains(chord.keyCode)
        else { return chord.displayString }
        return KeySymbolMapper.modifierSymbols(chord.modifiers) + String(letter).uppercased()
    }

    func chords(for command: HotkeyCommand) -> [KeyBinding] {
        byCommand[command] ?? []
    }

    static func overlappingLocals(
        for trigger: HotkeyTrigger, command: HotkeyCommand, in bindings: [HotkeyBinding],
        layout: [UInt16: UInt16]? = nil
    ) -> [HotkeyBinding] {
        guard let chord = trigger.chordBinding else { return [] }
        let keys = (layout ?? KeyboardLayoutKeyCode.charactersByKeyCode()).mapValues(KeyboardLayoutKeyCode.lowercased)
        return bindings.filter { row in
            row.command != command && row.command.isPresentationLocal
                && resolvedChords(for: row, layout: keys).contains(where: chord.conflicts(with:))
        }
    }

    func notes(for binding: HotkeyBinding, globalBindings: [HotkeyBinding]) -> [String] {
        let command = binding.command
        guard command.isPresentationLocal else {
            guard let chord = binding.binding.chordBinding else { return [] }
            var notes: [String] = []
            if overviewChords.contains(where: chord.conflicts(with:)) {
                notes.append(String(localized: "Overview uses this shortcut while it is open."))
            }
            return notes
        }

        let assigned = chords(for: command)
        var notes: [String] = []
        if case .overviewShortcut = command,
           assigned.contains(where: { chord in overviewToggleChords.contains(where: chord.conflicts(with:)) })
        {
            notes.append(String(localized: "The Overview toggle takes priority over this shortcut."))
        }
        if ambiguousCommands.contains(command) {
            notes
                .append(
                    String(
                        localized: "Another shortcut in this view uses the same key. The shared key is inactive where both actions are available."
                    )
                )
        }
        let active = assigned.filter { overviewMap[$0] == command }
        if globalBindings.contains(where: { row in
            active.contains { chord in row.binding.chordBinding?.conflicts(with: chord) == true }
        }) {
            notes
                .append(
                    String(
                        localized: "This shortcut takes priority over the matching global shortcut while this view is open."
                    )
                )
        }
        return notes
    }

    static func isValidLocalTrigger(_ trigger: HotkeyTrigger, for command: HotkeyCommand) -> Bool {
        switch trigger {
        case .presentationDefault,
             .unassigned: return true
        case .mouseButton: return false
        case let .chord(chord):
            guard chord.sidedModifiers.isEmpty, chord.keyCode != UInt32(kVK_Escape) else { return false }
            if chord.modifiers != 0 { return true }
            switch Int(chord.keyCode) {
            case kVK_Tab,
                 kVK_Home,
                 kVK_End,
                 kVK_PageUp,
                 kVK_PageDown,
                 kVK_F1,
                 kVK_F2,
                 kVK_F3,
                 kVK_F4,
                 kVK_F5,
                 kVK_F6,
                 kVK_F7,
                 kVK_F8,
                 kVK_F9,
                 kVK_F10,
                 kVK_F11,
                 kVK_F12,
                 kVK_F13,
                 kVK_F14,
                 kVK_F15,
                 kVK_F16,
                 kVK_F17,
                 kVK_F18,
                 kVK_F19,
                 kVK_F20:
                return true
            default: return false
            }
        }
    }

    private static func resolvedChords(for row: HotkeyBinding, layout: [UInt16: UInt16]) -> [KeyBinding] {
        guard row.binding == .presentationDefault else {
            guard let chord = row.binding.chordBinding, isValidLocalTrigger(row.binding, for: row.command)
            else { return [] }
            return [chord]
        }
        guard let spec = ActionCatalog.spec(for: row.command) else { return [] }
        let primary = spec.defaultBinding
        let fallback = UInt16(primary.keyCode)
        var keyCodes = [fallback]
        if let letter = layoutLetter(for: row.command) {
            keyCodes = letterKeyCodes(letter, fallback: fallback, layout: layout)
        }
        return keyCodes.map { KeyBinding(keyCode: UInt32($0), modifiers: primary.modifiers) }
    }

    private static func layoutLetter(for command: HotkeyCommand) -> Unicode.Scalar? {
        switch command {
        case .overviewShortcut(.closeSelection): "w"
        default: nil
        }
    }

    private static func letterKeyCodes(
        _ letter: Unicode.Scalar, fallback: UInt16, layout: [UInt16: UInt16]
    ) -> [UInt16] {
        let character = KeyboardLayoutKeyCode.letter(letter)
        var matches = layout.keys.filter { layout[$0] == character }.sorted()
        if layout[fallback].map({ $0 > 127 }) ?? true { matches.append(fallback) }
        return matches
    }
}
