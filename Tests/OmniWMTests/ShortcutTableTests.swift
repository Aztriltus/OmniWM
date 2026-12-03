// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import OmniWM
import XCTest

/// The fixed shortcut table and the one modifier setting it is drawn with.
@MainActor
final class ShortcutTableTests: XCTestCase {
    func testThereAreThirteenShortcutsOnePerAction() {
        XCTAssertEqual(ShortcutTable.all.count, 13)
        XCTAssertEqual(Set(ShortcutTable.all.map(\.action)), Set(ShortcutAction.allCases))
        XCTAssertEqual(ShortcutAction.allCases.count, 13)
    }

    func testEveryKeyCombinationIsUnique() {
        struct Combination: Hashable {
            let keyCode: UInt32
            let modifiers: UInt32
        }
        let combinations = ShortcutTable.all.map {
            Combination(keyCode: $0.keyCode, modifiers: $0.carbonModifiers(with: .default))
        }
        XCTAssertEqual(Set(combinations).count, combinations.count)
    }

    func testEveryActionIsHandled() {
        // `CommandHandler` switches over every action; this pins which ones are undoable.
        let undoable = Set(ShortcutAction.allCases.filter(CommandHandler.recordsLayoutChange))
        XCTAssertEqual(undoable, [.moveLeft, .moveRight, .moveUp, .moveDown, .wider, .narrower, .fullWidth, .tabs])
    }

    func testLabelsAreShort() {
        for shortcut in ShortcutTable.all {
            let words = shortcut.label.split(separator: " ").count
            XCTAssertTrue((1 ... 3).contains(words), shortcut.label)
        }
    }

    func testKeysMatchThePlannedInterface() {
        func shortcut(_ action: ShortcutAction) -> Shortcut {
            ShortcutTable.shortcut(for: action)
        }
        XCTAssertEqual(shortcut(.moveLeft).keyCode, UInt32(kVK_LeftArrow))
        XCTAssertTrue(shortcut(.moveLeft).addsShift)
        XCTAssertEqual(shortcut(.wider).keyCode, UInt32(kVK_ANSI_Equal))
        XCTAssertEqual(shortcut(.narrower).keyCode, UInt32(kVK_ANSI_Minus))
        XCTAssertEqual(shortcut(.fullWidth).keyCode, UInt32(kVK_Return))
        XCTAssertEqual(shortcut(.overview).keyCode, UInt32(kVK_ANSI_O))
        XCTAssertEqual(shortcut(.undo).keyCode, shortcut(.redo).keyCode)
        XCTAssertFalse(shortcut(.undo).addsShift)
        XCTAssertTrue(shortcut(.redo).addsShift)
    }

    func testDisplayUsesTheCurrentModifierInMenuOrder() throws {
        XCTAssertEqual(ShortcutTable.shortcut(for: .moveLeft).display(with: .default), "⌃⇧⌘←")
        XCTAssertEqual(ShortcutTable.shortcut(for: .tabs).display(with: .default), "⌃⌘T")
        let optionCommand = try XCTUnwrap(ShortcutModifier(validating: [.option, .command]))
        XCTAssertEqual(ShortcutTable.shortcut(for: .redo).display(with: optionCommand), "⌥⇧⌘Z")
    }

    func testCarbonModifiersAddShiftOnlyWhereTheTableSays() {
        let modifier = ShortcutModifier.default
        XCTAssertEqual(ShortcutTable.shortcut(for: .tabs).carbonModifiers(with: modifier), UInt32(controlKey | cmdKey))
        XCTAssertEqual(
            ShortcutTable.shortcut(for: .moveUp).carbonModifiers(with: modifier),
            UInt32(controlKey | cmdKey | shiftKey)
        )
    }
}

final class ShortcutModifierTests: XCTestCase {
    func testDefaultIsControlCommand() {
        XCTAssertEqual(ShortcutModifier.default.keys, [.control, .command])
        XCTAssertEqual(ShortcutModifier.default.symbols, "⌃⌘")
    }

    func testNeedsControlOptionOrCommandAndNeverShift() {
        XCTAssertNil(ShortcutModifier(validating: []))
        XCTAssertNil(ShortcutModifier(validating: [.shift]))
        XCTAssertNotNil(ShortcutModifier(validating: [.option]))
        XCTAssertNil(ShortcutModifier(validating: [.command, .shift]))
        XCTAssertNil(ShortcutModifier(validating: [.command, .shift, .option, .control]))
        XCTAssertEqual(ShortcutModifier(validating: [.command, .option, .control])?.symbols, "⌃⌥⌘")
    }

    /// With Shift in the modifier, undo and redo would be the same key and the moves would have no plain form.
    func testNoShortcutCollidesWithAnotherForAnyValidModifier() {
        let keys: [ShortcutModifier.Key] = [.control, .option, .command]
        for mask in 1 ..< 8 {
            let chosen = Set(keys.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
            guard let modifier = ShortcutModifier(validating: chosen) else { return XCTFail("\(chosen)") }
            let combinations = ShortcutTable.all.map { [$0.keyCode: $0.carbonModifiers(with: modifier)] }
            XCTAssertEqual(Set(combinations).count, ShortcutTable.all.count, "\(chosen)")
        }
    }

    func testReadsHeldModifiersFromAnEvent() {
        XCTAssertEqual(ShortcutModifier(eventFlags: [.control, .option, .capsLock])?.keys, [.control, .option])
        XCTAssertNil(ShortcutModifier(eventFlags: [.shift]))
        XCTAssertNil(ShortcutModifier(eventFlags: [.command, .shift]))
        XCTAssertNil(ShortcutModifier(eventFlags: [.function]))
    }

    func testStoredAsKeyNames() throws {
        let modifier = try XCTUnwrap(ShortcutModifier(validating: [.option, .command]))
        let data = try JSONEncoder().encode(modifier)
        XCTAssertEqual(String(data: data, encoding: .utf8), #"["option","command"]"#)
        XCTAssertEqual(try JSONDecoder().decode(ShortcutModifier.self, from: data), modifier)
    }

    func testRejectsUnknownNamesAndAnyShift() {
        XCTAssertThrowsError(try JSONDecoder().decode(ShortcutModifier.self, from: Data(#"["shift"]"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(ShortcutModifier.self, from: Data(#"["control","shift"]"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(ShortcutModifier.self, from: Data(#"["hyper"]"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(ShortcutModifier.self, from: Data(#"["control","fn"]"#.utf8)))
    }
}
