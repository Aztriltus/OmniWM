// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class DesktopTileAdmissionTests: XCTestCase {
    private let floatRule = UUID()

    private func facts(
        subrole: String = kAXStandardWindowSubrole as String,
        fullscreenButton: Bool = true,
        isModal: Bool? = false
    ) -> WindowRuleFacts {
        WindowRuleFacts(
            appName: "App",
            ax: AXWindowFacts(
                role: kAXWindowRole as String,
                subrole: subrole,
                title: "Window",
                hasCloseButton: true,
                hasFullscreenButton: fullscreenButton,
                fullscreenButtonEnabled: fullscreenButton,
                hasZoomButton: true,
                hasMinimizeButton: true,
                appPolicy: .regular,
                bundleId: "com.example.app",
                attributeFetchSucceeded: true,
                isMain: true,
                isModal: isModal
            ),
            sizeConstraints: nil,
            windowServer: nil
        )
    }

    private func decision(
        _ disposition: WindowDecisionDisposition,
        source: WindowDecisionSource,
        layoutRule: UUID? = nil
    ) -> WindowDecision {
        WindowDecision(
            disposition: disposition,
            source: source,
            layoutDecisionKind: layoutRule == nil ? .fallbackLayout : .explicitLayout,
            ruleEffects: .none,
            admissionHints: .none,
            ruleProvenance: WindowRuleProvenance(layout: layoutRule),
            heuristicReasons: [],
            deferredReason: nil
        )
    }

    func testAWindowFloatedWithModGJoinsTheTile() {
        XCTAssertTrue(DesktopTileAdmission.joinsDesktopTile(
            decision(.floating, source: .manualOverride),
            facts: facts()
        ))
    }

    func testAnOrdinaryWindowOfAnAppThatFloatsJoinsTheTile() {
        XCTAssertTrue(DesktopTileAdmission.joinsDesktopTile(
            decision(.floating, source: .userRule(floatRule), layoutRule: floatRule),
            facts: facts()
        ))
    }

    func testDialogsPanelsAndUtilityWindowsOfAnAppThatFloatsStayOutOfTheTile() {
        let floated = decision(.floating, source: .userRule(floatRule), layoutRule: floatRule)

        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(floated, facts: facts(subrole: kAXDialogSubrole as String)))
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(
            floated, facts: facts(subrole: kAXFloatingWindowSubrole as String)
        ))
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(floated, facts: facts(fullscreenButton: false)))
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(floated, facts: facts(isModal: true)))
    }

    func testWindowsThatFloatOnTheirOwnStayOutOfTheTile() {
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(decision(.floating, source: .heuristic), facts: facts()))
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(
            decision(.floating, source: .builtInRule("ownedWindow")),
            facts: facts()
        ))
        // A user rule that only sets a minimum size does not float the window; the heuristic did.
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(
            decision(.floating, source: .userRule(floatRule)),
            facts: facts(subrole: kAXDialogSubrole as String)
        ))
    }

    func testTiledWindowsAreNotTileMembers() {
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(decision(.managed, source: .manualOverride), facts: facts()))
    }

    func testTheDecisionCarriesTheAnswerInItsAdmissionHints() {
        let floated = DesktopTileAdmission.applying(to: decision(.floating, source: .manualOverride), facts: facts())
        let tiled = DesktopTileAdmission.applying(to: decision(.managed, source: .heuristic), facts: facts())

        XCTAssertTrue(floated.admissionHints.joinsDesktopTile)
        XCTAssertEqual(floated.disposition, .floating)
        XCTAssertFalse(tiled.admissionHints.joinsDesktopTile)
    }
}
