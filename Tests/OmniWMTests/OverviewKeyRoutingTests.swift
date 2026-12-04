// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import OmniWM
import XCTest

/// Which keyboard events Overview's event tap consumes, and what it hands to Overview. Pure.
final class OverviewKeyRoutingTests: XCTestCase {
    private let modifier = ShortcutModifier.default // Control + Command
    private var open: OverviewKeyRouting {
        .open(modifier: modifier)
    }

    private func key(_ code: Int) -> UInt16 {
        UInt16(code)
    }

    func testKeysPassThroughUntouchedWhenOverviewIsClosed() {
        let closed = OverviewKeyRouting.closed
        for code in [kVK_Escape, kVK_ANSI_A, kVK_LeftArrow, kVK_Return, kVK_Tab] {
            XCTAssertEqual(closed.route(.keyDown, keyCode: key(code), flags: []), .pass, "\(code)")
        }
        XCTAssertEqual(closed.route(.keyDown, keyCode: key(kVK_ANSI_W), flags: [.command]), .pass)
        XCTAssertEqual(closed.route(.flagsChanged, keyCode: key(kVK_Shift), flags: [.shift]), .pass)
    }

    func testOverviewKeysAreConsumedAndDeliveredWhileOpen() {
        let consumed: [(Int, NSEvent.ModifierFlags)] = [
            (kVK_Escape, []), (kVK_Return, []), (kVK_LeftArrow, []), (kVK_DownArrow, []), (kVK_Tab, []),
            (kVK_Tab, [.shift]), (kVK_ANSI_W, [.command]), (kVK_ANSI_A, []), (kVK_ANSI_A, [.shift]),
            (kVK_Delete, []), (kVK_Space, []),
            // Anything else is kept from the app behind Overview too, Command-Q included.
            (kVK_ANSI_Q, [.command]), (kVK_ANSI_C, [.command])
        ]
        for (code, flags) in consumed {
            XCTAssertEqual(open.route(.keyDown, keyCode: key(code), flags: flags), .consume(deliver: true), "\(code)")
        }
    }

    func testModifierChangesAreConsumedButNotDelivered() {
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_Shift), flags: [.shift]), .consume(deliver: false))
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_Option), flags: [.option]), .consume(deliver: false))
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_Shift), flags: []), .consume(deliver: false))
    }

    /// The product's shortcuts arrive through Carbon; the tap leaves them alone so they are handled once.
    func testTheProductsShortcutsPassToCarbon() {
        let base: NSEvent.ModifierFlags = [.control, .command]
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_O), flags: base), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_Equal), flags: base), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_Minus), flags: base), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_Z), flags: base), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_Z), flags: base.union(.shift)), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_LeftArrow), flags: base.union(.shift)), .pass)
        // Device-dependent bits and Caps Lock do not stop the match.
        let noisy = NSEvent.ModifierFlags(rawValue: base.rawValue | 0x0000_0101 | NSEvent.ModifierFlags.capsLock.rawValue)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_O), flags: noisy), .pass)
        // The same key with other modifiers is not a shortcut: Overview takes it.
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_ANSI_O), flags: [.command]), .consume(deliver: true))
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_LeftArrow), flags: base), .consume(deliver: true))
    }

    func testTheShortcutsFollowTheChosenModifier() {
        let optionCommand = ShortcutModifier(validating: [.option, .command])!
        let routing = OverviewKeyRouting.open(modifier: optionCommand)
        XCTAssertEqual(routing.route(.keyDown, keyCode: key(kVK_ANSI_O), flags: [.option, .command]), .pass)
        XCTAssertEqual(
            routing.route(.keyDown, keyCode: key(kVK_ANSI_O), flags: [.control, .command]), .consume(deliver: true)
        )
        XCTAssertEqual(OverviewKeyRouting.shortcutCombos(modifier: optionCommand, table: ShortcutTable.all).count, 13)
    }

    func testTheSystemAppSwitcherStillWorks() {
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_Tab), flags: [.command]), .pass)
        XCTAssertEqual(open.route(.keyDown, keyCode: key(kVK_Tab), flags: [.command, .shift]), .pass)
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_Command), flags: []), .pass)
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_RightCommand), flags: [.command]), .pass)
        XCTAssertEqual(open.route(.flagsChanged, keyCode: key(kVK_Shift), flags: [.command, .shift]), .pass)
    }

    func testOtherEventTypesPass() {
        XCTAssertEqual(open.route(.keyUp, keyCode: key(kVK_Escape), flags: []), .pass)
        XCTAssertEqual(open.route(.leftMouseDown, keyCode: 0, flags: []), .pass)
    }

    // MARK: Characters for the filter

    func testCharactersFromTheEventsUnicodeString() {
        XCTAssertEqual(OverviewKeyText.characters(from: Array("a".utf16)), "a")
        XCTAssertEqual(OverviewKeyText.characters(from: Array("é".utf16)), "é")
        XCTAssertNil(OverviewKeyText.characters(from: []))
    }

    func testTheFilterTakesOneLetterDigitOrSpace() {
        XCTAssertEqual(OverviewKeyText.filterCharacter("a"), "a")
        XCTAssertEqual(OverviewKeyText.filterCharacter("A"), "A")
        XCTAssertEqual(OverviewKeyText.filterCharacter("7"), "7")
        XCTAssertEqual(OverviewKeyText.filterCharacter(" "), " ")
        XCTAssertEqual(OverviewKeyText.filterCharacter("é"), "é")
        XCTAssertNil(OverviewKeyText.filterCharacter("´"))
        XCTAssertNil(OverviewKeyText.filterCharacter("\u{1B}"))
        XCTAssertNil(OverviewKeyText.filterCharacter("ab"))
        XCTAssertNil(OverviewKeyText.filterCharacter(nil))
    }

    @MainActor
    func testATappedKeyPressMapsToTheSameActionAsAnAppKitOne() {
        let press = OverviewKeyPress(
            keyCode: key(kVK_ANSI_K), modifierFlags: [.shift], characters: "K", isRepeat: false
        )
        let result = OverviewInputHandler.keyHandlingResult(
            keyCode: press.keyCode, modifierFlags: press.modifierFlags, charactersIgnoringModifiers: press.characters
        )
        XCTAssertEqual(result.action, .appendToSearch("K"))
        let backspace = OverviewInputHandler.keyHandlingResult(
            keyCode: key(kVK_Delete), modifierFlags: [], charactersIgnoringModifiers: "\u{7F}"
        )
        XCTAssertEqual(backspace.action, .deleteBackward)
    }

    // MARK: Keyboard source and dismissal

    func testTheTapIsTheSourceUnlessSecureInputOrNoTap() {
        XCTAssertEqual(OverviewKeyboardInputPolicy.source(tapLive: true, secureInputActive: false), .eventTap)
        XCTAssertEqual(OverviewKeyboardInputPolicy.source(tapLive: true, secureInputActive: true), .keyPanel)
        XCTAssertEqual(OverviewKeyboardInputPolicy.source(tapLive: false, secureInputActive: false), .keyPanel)
    }

    func testThePanelBecomesKeyOnlyInTheFallbackAndOnlyOnceSettled() {
        XCTAssertFalse(OverviewKeyboardInputPolicy.makesPanelKey(source: .eventTap, zoomSettled: true))
        XCTAssertFalse(OverviewKeyboardInputPolicy.makesPanelKey(source: .eventTap, zoomSettled: false))
        XCTAssertFalse(OverviewKeyboardInputPolicy.makesPanelKey(source: .keyPanel, zoomSettled: false))
        XCTAssertTrue(OverviewKeyboardInputPolicy.makesPanelKey(source: .keyPanel, zoomSettled: true))
    }

    func testAnotherAppBecomingActiveDismissesAnOpenOverview() {
        let own: pid_t = 50
        XCTAssertTrue(OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: 70, ownPID: own, overviewOpen: true, closing: false
        ))
        XCTAssertFalse(OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: own, ownPID: own, overviewOpen: true, closing: false
        ))
        // Closing on a selection: the selected window's app becoming active is Overview's own doing.
        XCTAssertFalse(OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: 70, ownPID: own, overviewOpen: true, closing: true
        ))
        XCTAssertFalse(OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: 70, ownPID: own, overviewOpen: false, closing: false
        ))
        XCTAssertFalse(OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: nil, ownPID: own, overviewOpen: true, closing: false
        ))
    }
}
