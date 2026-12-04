// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
@testable import OmniWM
import XCTest

/// The window rules the product ships: the user's floating-apps list, the built-in minimum sizes, and which
/// windows float on their own. Rules are built the way `SettingsStore` builds them.
@MainActor
final class ProductWindowRulesTests: XCTestCase {
    private func engine(floatingApps: [String] = []) -> WindowRuleEngine {
        let engine = WindowRuleEngine(inputMethodBundleIds: [])
        engine.rebuild(rules: SettingsStore.appRules(floatingApps: floatingApps))
        return engine
    }

    private func facts(
        bundleId: String,
        subrole: String = kAXStandardWindowSubrole as String,
        role: String = kAXWindowRole as String,
        hasCloseButton: Bool = true,
        hasFullscreenButton: Bool = true,
        fullscreenButtonEnabled: Bool? = nil,
        appPolicy: NSApplication.ActivationPolicy = .regular,
        isModal: Bool? = false,
        windowServer: WindowServerInfo? = nil
    ) -> WindowRuleFacts {
        WindowRuleFacts(
            appName: "App",
            ax: AXWindowFacts(
                role: role,
                subrole: subrole,
                title: "Window",
                hasCloseButton: hasCloseButton,
                hasFullscreenButton: hasFullscreenButton,
                fullscreenButtonEnabled: fullscreenButtonEnabled ?? hasFullscreenButton,
                hasZoomButton: true,
                hasMinimizeButton: true,
                appPolicy: appPolicy,
                bundleId: bundleId,
                attributeFetchSucceeded: true,
                isMain: true,
                isModal: isModal
            ),
            sizeConstraints: nil,
            windowServer: windowServer
        )
    }

    /// Whether the window joins the desktop tile, its app having another window on the strip.
    private func joinsTile(_ decision: WindowDecision, _ facts: WindowRuleFacts) -> Bool {
        DesktopTileAdmission.joinsDesktopTile(decision, facts: facts, appHasWindowOnStrip: true)
    }

    // MARK: Unknown apps tile

    func testAnUnknownAppsStandardWindowTiles() {
        let facts = facts(bundleId: "com.example.unknown")
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .managed)
        XCTAssertEqual(decision.source, .heuristic)
        XCTAssertFalse(joinsTile(decision, facts))
    }

    func testAnUnknownAppCarriesNoMinimumSize() {
        let decision = engine().decision(for: facts(bundleId: "com.example.unknown"), token: nil, appFullscreen: false)

        XCTAssertEqual(decision.ruleEffects, .none)
    }

    // MARK: The apps that float

    func testEveryStandardWindowOfAListedAppFloats() {
        let engine = engine(floatingApps: ["com.example.notes", "com.example.mail"])

        for bundleId in ["com.example.notes", "com.example.mail"] {
            let decision = engine.decision(for: facts(bundleId: bundleId), token: nil, appFullscreen: false)
            XCTAssertEqual(decision.disposition, .floating, bundleId)
            XCTAssertEqual(decision.layoutDecisionKind, .explicitLayout, bundleId)
        }
    }

    func testAnAppThatIsNotListedStillTilesWhenOthersFloat() {
        let engine = engine(floatingApps: ["com.example.notes"])

        let decision = engine.decision(for: facts(bundleId: "com.example.editor"), token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .managed)
    }

    func testAStandardWindowOfAListedAppJoinsTheDesktopTile() {
        let engine = engine(floatingApps: ["com.example.notes"])
        let facts = facts(bundleId: "com.example.notes")

        let decision = engine.decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testRemovingAnAppFromTheListMakesItsWindowsTileAgain() {
        let engine = engine(floatingApps: ["com.example.notes"])
        let facts = facts(bundleId: "com.example.notes")
        XCTAssertEqual(engine.decision(for: facts, token: nil, appFullscreen: false).disposition, .floating)

        engine.rebuild(rules: SettingsStore.appRules(floatingApps: []))

        XCTAssertEqual(engine.decision(for: facts, token: nil, appFullscreen: false).disposition, .managed)
    }

    func testANonModalDialogOfAListedAppFloatsInTheDesktopTile() {
        let engine = engine(floatingApps: ["com.example.notes"])
        let facts = facts(bundleId: "com.example.notes", subrole: kAXDialogSubrole as String)

        let decision = engine.decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testAListedAppKeepsItsMinimumSizeWhileFloating() throws {
        let rule = try XCTUnwrap(FixedSettings.appMinimumSizeRules.first { $0.bundleId == "com.google.Chrome" })
        let engine = engine(floatingApps: ["com.google.Chrome"])

        let decision = engine.decision(for: facts(bundleId: "com.google.Chrome"), token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertEqual(decision.ruleEffects.minWidth, rule.minWidth)
        XCTAssertEqual(decision.ruleEffects.minHeight, rule.minHeight)
    }

    // MARK: Built-in minimum sizes

    func testEveryListedBundleIdGetsItsMinimumSizeAndStillTiles() {
        let engine = engine()
        XCTAssertFalse(FixedSettings.appMinimumSizeRules.isEmpty)

        for rule in FixedSettings.appMinimumSizeRules {
            let decision = engine.decision(for: facts(bundleId: rule.bundleId), token: nil, appFullscreen: false)

            XCTAssertEqual(decision.disposition, .managed, rule.bundleId)
            XCTAssertEqual(decision.ruleEffects.minWidth, rule.minWidth, rule.bundleId)
            XCTAssertEqual(decision.ruleEffects.minHeight, rule.minHeight, rule.bundleId)
        }
    }

    func testTheMinimumSizesOfSomeKnownAppsAreExactlyWhatIsListed() {
        let engine = engine()
        let expected: [String: (Double, Double)] = [
            "com.google.Chrome": (500, 375),
            "com.apple.Safari": (574, 220),
            "com.mitchellh.ghostty": (90, 48),
            "com.microsoft.Outlook": (930, 650)
        ]

        for (bundleId, size) in expected {
            let effects = engine.decision(for: facts(bundleId: bundleId), token: nil, appFullscreen: false).ruleEffects
            XCTAssertEqual(effects.minWidth, size.0, bundleId)
            XCTAssertEqual(effects.minHeight, size.1, bundleId)
        }
    }

    func testBundleIdsMatchExactlyNotByPrefix() {
        let decision = engine().decision(
            for: facts(bundleId: "com.google.Chrome.canary"), token: nil, appFullscreen: false
        )

        XCTAssertEqual(decision.ruleEffects, .none)
    }

    func testEachBuiltInMinimumSizeHasItsOwnStableIdentity() {
        let ids = FixedSettings.appMinimumSizeRules.map(\.id)

        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(FixedSettings.appMinimumSizeRules.map(\.bundleId)).count, ids.count)
    }

    // MARK: Windows that float on their own join the desktop tile

    func testANonModalDialogIsADesktopTileMember() {
        let facts = facts(bundleId: "com.example.app", subrole: kAXDialogSubrole as String)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertEqual(decision.source, .heuristic)
        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testAFloatingPanelIsADesktopTileMember() {
        let facts = facts(bundleId: "com.example.app", subrole: kAXFloatingWindowSubrole as String)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testAModalDialogOfAnAppWithAWindowOnTheStripStaysOverIt() {
        let facts = facts(bundleId: "com.example.app", subrole: kAXDialogSubrole as String, isModal: true)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertFalse(joinsTile(decision, facts))
    }

    func testASheetBelongingToAnotherWindowIsNeitherTiledNorFloated() {
        let sheet = WindowServerInfo(
            id: 40, pid: 400, level: 0, frame: .zero, tags: 0, attributes: 0, parentId: 39
        )
        let facts = facts(bundleId: "com.example.app", subrole: "AXSheet", windowServer: sheet)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .unmanaged)
        XCTAssertFalse(joinsTile(decision, facts))
    }

    func testAWindowWithoutAFullscreenButtonFloatsInTheDesktopTile() {
        let facts = facts(bundleId: "com.example.app", hasFullscreenButton: false)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertEqual(decision.heuristicReasons, [.missingFullscreenButton])
        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testAWindowWhoseFullscreenButtonIsDisabledFloatsInTheDesktopTile() {
        let facts = facts(bundleId: "com.example.app", fullscreenButtonEnabled: false)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertEqual(decision.heuristicReasons, [.disabledFullscreenButton])
        XCTAssertTrue(joinsTile(decision, facts))
    }

    func testAnAccessoryAppWindowWithoutACloseButtonStaysUnmanaged() {
        let facts = facts(bundleId: "com.example.menubar", hasCloseButton: false, appPolicy: .accessory)
        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .unmanaged)
        XCTAssertFalse(joinsTile(decision, facts))
    }

    func testAnAccessoryAppWindowWithACloseButtonTilesLikeAnyOther() {
        let facts = facts(bundleId: "com.example.menubar", appPolicy: .accessory)

        let decision = engine().decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertEqual(decision.disposition, .managed)
    }

    func testAModalWindowOfAListedAppStaysOutOfTheDesktopTile() {
        let engine = engine(floatingApps: ["com.example.notes"])
        let facts = facts(bundleId: "com.example.notes", isModal: true)

        let decision = engine.decision(for: facts, token: nil, appFullscreen: false)

        XCTAssertFalse(joinsTile(decision, facts))
    }

    func testAWindowFloatedByHandJoinsTheDesktopTileEvenInAnUnlistedApp() {
        let facts = facts(bundleId: "com.example.unknown")
        let tiled = engine().decision(for: facts, token: nil, appFullscreen: false)

        let floated = WindowRuleEngine.applyingManualOverride(tiled, manualOverride: .forceFloat)

        XCTAssertEqual(floated.disposition, .floating)
        XCTAssertTrue(joinsTile(floated, facts))
    }
}
