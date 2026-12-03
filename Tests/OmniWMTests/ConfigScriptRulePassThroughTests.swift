// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
@testable import OmniWM
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

@MainActor
final class ConfigScriptRulePassThroughTests: XCTestCase {
    private let bundle = "com.mitchellh.ghostty"
    private let keys = ["Option+H", "LeftOption+L", "Hyper+J"]

    private func ruleSource(_ passThrough: String, id: UUID? = nil) -> String {
        let explicitID = id.map { "id = '\($0)', " } ?? ""
        return "{ \(explicitID)bundleId = '\(bundle)', passThrough = \(passThrough) }"
    }

    private func list(_ chords: [String]) -> String {
        "{ " + chords.map(SettingsLuauValue.quoted).joined(separator: ", ") + " }"
    }

    func testInitAndSettingsShareAValidatedPassThroughOnlyRule() async throws {
        let id = UUID()
        let source = ruleSource(list(keys), id: id)
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8))
        let accepted = try await ConfigScriptLoader().evaluate(
            Data("omniwm.rule \(source)".utf8), hyperMask: HyperKeyModifiers.default.carbonMask
        )
        let rule = try XCTUnwrap(accepted.rules.first?.rule)
        XCTAssertEqual(configured.export.appRules, [rule])
        let passThrough = rule.passThrough
        XCTAssertEqual(passThrough.chords, keys)
        XCTAssertTrue(rule.hasEffect)
        XCTAssertFalse(rule.hasWindowManagementEffect)
        XCTAssertTrue(rule.savedReport(runtimeRegexError: nil).isValid)

        let customMask = UInt32(controlKey | optionKey)
        let resolved = passThrough.resolve(hyperMask: customMask)
        XCTAssertEqual(resolved.map(\.modifiers), [UInt32(optionKey), UInt32(optionKey), customMask])
        XCTAssertEqual(
            try XCTUnwrap(resolved.dropFirst().first).sidedModifiers,
            SidedModifiers(left: UInt32(optionKey))
        )

        var draft = AppRuleDraft(rule: rule)
        draft.titleMatcherMode = .substring
        draft.titleSubstring = "Project"
        XCTAssertTrue(draft.isValid)
        let edited = draft.makeRule()
        var desired = configured.export
        desired.appRules = [edited]
        let sourceWithEdit = try configured.edit(from: configured.export, to: desired)
        XCTAssertNil(sourceWithEdit.question)
        XCTAssertEqual(try SettingsLuauDocument(sourceWithEdit.source).export.appRules, [edited])
        XCTAssertEqual(edited.passThrough, passThrough)
    }

    func testBothLoadersRejectInvalidListsAndChords() async throws {
        let limit = AppRuleShortcutPassThrough.maximumCount
        let oversizedChord = String(repeating: " ", count: AppRuleShortcutPassThrough.maximumChordBytes) + keys[0]
        let badKey = "Option+NotAKey"
        let cases = [
            ("'\(keys[0])'", "dense list"),
            ("{ one = '\(keys[0])' }", "dense list"),
            ("{ '\(keys[0])', [3] = '\(keys[1])' }", "dense list"),
            ("{ true }", "dense list"),
            (list([badKey]), badKey),
            (list(["Unassigned"]), "Unassigned"),
            (list([oversizedChord]), "too long"),
            (list(Array(repeating: keys[0], count: limit + 1)), "too many")
        ]
        let loader = ConfigScriptLoader()
        for (chords, diagnostic) in cases {
            let source = ruleSource(chords)
            let declaration = "omniwm.rule \(source)"
            do {
                _ = try await loader.evaluate(
                    Data(declaration.utf8), hyperMask: HyperKeyModifiers.default.carbonMask
                )
                XCTFail("init.luau accepted \(chords)")
            } catch let error as ConfigScriptError {
                XCTAssertEqual(error.line, declaration.split(separator: "\n").count)
                XCTAssertTrue(error.message.localizedCaseInsensitiveContains(diagnostic), error.message)
            }
            XCTAssertThrowsError(try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8)))
        }
    }

    func testBothLoadersAcceptTheListAndChordLimits() async throws {
        let padding = AppRuleShortcutPassThrough.maximumChordBytes - keys[0].utf8.count
        let chord = keys[0] + String(repeating: " ", count: padding)
        let chords = Array(repeating: chord, count: AppRuleShortcutPassThrough.maximumCount)
        let source = ruleSource(list(chords))
        let accepted = try await ConfigScriptLoader().evaluate(
            Data("omniwm.rule \(source)".utf8), hyperMask: HyperKeyModifiers.default.carbonMask
        )
        XCTAssertEqual(accepted.rules.first?.rule.passThrough.chords, chords)
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8))
        XCTAssertEqual(configured.export.appRules.first?.passThrough.chords, chords)
    }

    func testBothLoadersPreserveAnExplicitlyEmptyListOnARuleWithAnotherEffect() async throws {
        let fields = "bundleId = '\(bundle)', layout = 'float'"
        let rules = "{ \(fields), passThrough = {} }, { \(fields) }"
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(rules) } }".utf8))
        let source = "omniwm.rule { \(fields), passThrough = {} }\nomniwm.rule { \(fields) }"
        let script = try await ConfigScriptLoader().evaluate(
            Data(source.utf8), hyperMask: HyperKeyModifiers.default.carbonMask
        )
        let savedLists = configured.export.appRules.map(\.passThrough)
        XCTAssertEqual(script.rules.map(\.rule.passThrough), savedLists)
        XCTAssertEqual(savedLists.map(\.isSpecified), [true, false])
        XCTAssertTrue(savedLists.allSatisfy(\.isEmpty))
        let reopened = try SettingsLuauDocument(SettingsLuauDocument.initialSource(configured.export))
        XCTAssertEqual(reopened.export.appRules.map(\.passThrough), savedLists)
    }

}
