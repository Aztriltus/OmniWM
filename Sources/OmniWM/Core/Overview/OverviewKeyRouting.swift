// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import CoreGraphics

/// One key press as Overview's input handler reads it, from the keyboard event tap or (fallback) from an `NSEvent`.
struct OverviewKeyPress: Equatable, Sendable {
    let keyCode: UInt16
    /// Device-independent modifier flags; CoreGraphics and AppKit use the same bits.
    let modifierFlags: NSEvent.ModifierFlags
    /// The characters the key types with Shift applied (`charactersIgnoringModifiers`, or the event's Unicode string).
    let characters: String?
    let isRepeat: Bool

    init(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags, characters: String?, isRepeat: Bool) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        self.characters = characters
        self.isRepeat = isRepeat
    }

    init(_ event: NSEvent) {
        self.init(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            characters: event.charactersIgnoringModifiers,
            isRepeat: event.isARepeat
        )
    }
}

/// A key and the exact modifiers held with it (Shift, Control, Option, Command).
struct OverviewKeyCombo: Hashable, Sendable {
    let keyCode: UInt16
    let modifiers: NSEvent.ModifierFlags

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(OverviewKeyRouting.relevantModifiers)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers.rawValue)
    }
}

/// Which keyboard events the event tap takes while Overview is open. Pure, so the table is testable.
///
/// While Overview takes keyboard input (`isOpen`), key-down (and its repeats) and modifier changes are consumed, so
/// they never reach the app that stays active behind Overview, and key-downs go to Overview's input handler. Passed
/// through untouched: everything while Overview is closed; the product's own shortcuts (Carbon delivers them, so
/// consuming them here would lose them or, if Carbon saw them first, handle them twice); the system app switcher
/// (Command-Tab), and any modifier change with Command in it, so the switcher sees Command go up and can finish.
/// Key-up is not in the tap's mask at all: a stray key-up is ignored by apps, and Carbon needs the shortcut's key-up
/// to know a held shortcut was released.
struct OverviewKeyRouting: Equatable, Sendable {
    enum Route: Equatable {
        case pass
        /// Consumed; a key-down is handed to Overview.
        case consume(deliver: Bool)
    }

    static let relevantModifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]

    var isOpen = false
    /// The product's shortcuts with the current modifier.
    var shortcuts: Set<OverviewKeyCombo> = []

    static let closed = OverviewKeyRouting()

    static func open(modifier: ShortcutModifier, table: [Shortcut] = ShortcutTable.all) -> OverviewKeyRouting {
        OverviewKeyRouting(isOpen: true, shortcuts: shortcutCombos(modifier: modifier, table: table))
    }

    static func shortcutCombos(modifier: ShortcutModifier, table: [Shortcut]) -> Set<OverviewKeyCombo> {
        var base: NSEvent.ModifierFlags = []
        if modifier.control { base.insert(.control) }
        if modifier.option { base.insert(.option) }
        if modifier.command { base.insert(.command) }
        return Set(table.map { shortcut in
            OverviewKeyCombo(
                keyCode: UInt16(shortcut.keyCode),
                modifiers: shortcut.addsShift ? base.union(.shift) : base
            )
        })
    }

    func route(_ type: CGEventType, keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Route {
        guard isOpen else { return .pass }
        let held = flags.intersection(Self.relevantModifiers)
        switch type {
        case .keyDown:
            if shortcuts.contains(OverviewKeyCombo(keyCode: keyCode, modifiers: held)) { return .pass }
            if Self.isAppSwitcher(keyCode: keyCode, held: held) { return .pass }
            return .consume(deliver: true)
        case .flagsChanged:
            let commandKeys: Set<UInt16> = [UInt16(kVK_Command), UInt16(kVK_RightCommand)]
            if held.contains(.command) || commandKeys.contains(keyCode) { return .pass }
            return .consume(deliver: false)
        default:
            return .pass
        }
    }

    private static func isAppSwitcher(keyCode: UInt16, held: NSEvent.ModifierFlags) -> Bool {
        keyCode == UInt16(kVK_Tab) && (held == [.command] || held == [.command, .shift])
    }
}

/// The text a key typed, for the search filter. Plain characters only: dead keys and input-method composition are
/// not followed (a dead key types nothing here, and the composed character is not assembled).
enum OverviewKeyText {
    /// The UTF-16 units `CGEvent.keyboardGetUnicodeString` returned, as a string; nil when it typed nothing.
    static func characters(from units: [UniChar]) -> String? {
        guard !units.isEmpty else { return nil }
        let text = String(decoding: units, as: UTF16.self)
        return text.isEmpty ? nil : text
    }

    /// The single letter, digit or space the filter takes, or nil.
    static func filterCharacter(_ characters: String?) -> String? {
        guard let characters, characters.count == 1, let character = characters.first,
              character.isLetter || character.isNumber || character == " "
        else { return nil }
        return String(character)
    }
}

/// Where Overview's keyboard input comes from, and when Overview is dismissed by another app. Pure, so the table is
/// testable.
///
/// Normally the keyboard event tap (`OverviewKeyTap`): the panel never becomes key, so the window server's cursor
/// update on becoming key (hundreds of milliseconds measured inside `-[NSWindow becomeKeyWindow]`) never runs, and
/// the app the user was in stays active and key throughout. When the tap cannot see keys, because Secure Event Input
/// is on (a password field: taps receive no key events then) or the tap is missing or was disabled by the system, the
/// panel becomes key instead, once the zoom has settled and never during it.
enum OverviewKeyboardInputPolicy {
    enum Source: Equatable {
        case eventTap
        case keyPanel
    }

    static func source(tapLive: Bool, secureInputActive: Bool) -> Source {
        tapLive && !secureInputActive ? .eventTap : .keyPanel
    }

    /// Whether the panel becomes key now: only for the fallback, and only once the zoom has settled.
    static func makesPanelKey(source: Source, zoomSettled: Bool) -> Bool {
        source == .keyPanel && zoomSettled
    }

    /// Another app became active while Overview was up: dismiss, unless it is this app, or Overview is already
    /// closing (a selection focuses its window after the close, through the usual focus path).
    static func dismissesOnActivation(activatedPID: pid_t?, ownPID: pid_t, overviewOpen: Bool, closing: Bool) -> Bool {
        guard overviewOpen, !closing, let activatedPID else { return false }
        return activatedPID != ownPID
    }
}
