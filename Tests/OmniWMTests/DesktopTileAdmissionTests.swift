// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class DesktopTileAdmissionTests: XCTestCase {
    private let floatRule = UUID()

    private func facts(
        role: String = kAXWindowRole as String,
        subrole: String = kAXStandardWindowSubrole as String,
        fullscreenButton: Bool = true,
        closeButton: Bool = true,
        appPolicy: NSApplication.ActivationPolicy = .regular,
        isModal: Bool? = false,
        parentId: UInt32 = 0
    ) -> WindowRuleFacts {
        WindowRuleFacts(
            appName: "App",
            ax: AXWindowFacts(
                role: role,
                subrole: subrole,
                title: "Window",
                hasCloseButton: closeButton,
                hasFullscreenButton: fullscreenButton,
                fullscreenButtonEnabled: fullscreenButton,
                hasZoomButton: true,
                hasMinimizeButton: true,
                appPolicy: appPolicy,
                bundleId: "com.example.app",
                attributeFetchSucceeded: true,
                isMain: true,
                isModal: isModal
            ),
            sizeConstraints: nil,
            windowServer: WindowServerInfo(
                id: 40, pid: 7, level: 0, frame: CGRect(x: 0, y: 0, width: 600, height: 400), parentId: parentId
            )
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

    private func joins(
        _ decision: WindowDecision,
        _ facts: WindowRuleFacts,
        appHasWindowOnStrip: Bool = true
    ) -> Bool {
        DesktopTileAdmission.joinsDesktopTile(decision, facts: facts, appHasWindowOnStrip: appHasWindowOnStrip)
    }

    // MARK: Standalone floating windows are members, however they came to float

    func testEveryStandaloneFloatingWindowJoinsTheTile() {
        let cases: [(String, WindowDecision, WindowRuleFacts)] = [
            ("Mod+G", decision(.floating, source: .manualOverride), facts()),
            ("an app that floats", decision(.floating, source: .userRule(floatRule), layoutRule: floatRule), facts()),
            ("a built-in rule", decision(.floating, source: .builtInRule("defaultFloatingApp")), facts()),
            ("no fullscreen button", decision(.floating, source: .heuristic), facts(fullscreenButton: false)),
            ("a dialog subrole", decision(.floating, source: .heuristic), facts(subrole: kAXDialogSubrole as String)),
            (
                "a floating panel",
                decision(.floating, source: .heuristic),
                facts(subrole: kAXFloatingWindowSubrole as String)
            ),
            (
                "an accessory window",
                decision(.floating, source: .heuristic),
                facts(closeButton: false, appPolicy: .accessory)
            ),
            // A modal window of an app with nothing else on the strip stands on its own.
            ("a lone modal", decision(.floating, source: .heuristic), facts(isModal: true))
        ]
        for (name, decision, facts) in cases {
            XCTAssertTrue(joins(decision, facts, appHasWindowOnStrip: name != "a lone modal"), name)
        }
    }

    // MARK: Attached windows stay over their parent

    func testWindowsAttachedToAnotherWindowStayOutOfTheTile() {
        let floated = decision(.floating, source: .heuristic)

        XCTAssertFalse(joins(floated, facts(role: kAXSheetRole as String)), "sheet role")
        XCTAssertFalse(joins(floated, facts(subrole: kAXSheetRole as String)), "sheet subrole")
        XCTAssertFalse(joins(floated, facts(parentId: 12)), "a child of another window")
        XCTAssertFalse(joins(floated, facts(subrole: kAXDialogSubrole as String, isModal: true)), "an alert")
        XCTAssertFalse(
            joins(decision(.floating, source: .userRule(floatRule), layoutRule: floatRule), facts(isModal: true)),
            "a modal of an app that floats"
        )
    }

    func testMembershipDecidedAtAdmissionSurvivesOtherWindowsOfTheApp() {
        let floated = decision(.floating, source: .heuristic)
        let modal = facts(isModal: true)

        // Admitted alone, a modal joins; a sibling opening later does not push it out.
        XCTAssertTrue(DesktopTileAdmission.joinsDesktopTile(
            floated, facts: modal, appHasWindowOnStrip: true, admittedMembership: true
        ))
        // Admitted beside a sibling, it stays out when the sibling closes.
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(
            floated, facts: modal, appHasWindowOnStrip: false, admittedMembership: false
        ))
        // The explicit toggle decides again.
        XCTAssertTrue(DesktopTileAdmission.joinsDesktopTile(
            decision(.floating, source: .manualOverride), facts: modal, appHasWindowOnStrip: true, admittedMembership: false
        ))
        XCTAssertFalse(DesktopTileAdmission.joinsDesktopTile(
            decision(.managed, source: .manualOverride), facts: modal, appHasWindowOnStrip: false, admittedMembership: true
        ))
    }

    func testAWindowThatIsItsOwnParentIsNotAttached() {
        XCTAssertTrue(joins(decision(.floating, source: .heuristic), facts(parentId: 40)))
    }

    func testModGFloatsJoinEvenWhenModal() {
        XCTAssertTrue(joins(decision(.floating, source: .manualOverride), facts(isModal: true)))
    }

    // MARK: Tiled and unmanaged windows are not members

    func testTiledAndUnmanagedWindowsAreNotMembers() {
        XCTAssertFalse(joins(decision(.managed, source: .manualOverride), facts()))
        XCTAssertFalse(joins(decision(.managed, source: .heuristic), facts()))
        XCTAssertFalse(joins(decision(.unmanaged, source: .builtInRule("externalSurface")), facts()))
        XCTAssertFalse(joins(decision(.undecided, source: .heuristic), facts()))
    }

    func testTheDecisionCarriesTheAnswerInItsAdmissionHints() {
        let floated = DesktopTileAdmission.applying(
            to: decision(.floating, source: .heuristic), facts: facts(), appHasWindowOnStrip: true
        )
        let attached = DesktopTileAdmission.applying(
            to: decision(.floating, source: .heuristic), facts: facts(isModal: true), appHasWindowOnStrip: true
        )
        let tiled = DesktopTileAdmission.applying(
            to: decision(.managed, source: .heuristic), facts: facts(), appHasWindowOnStrip: true
        )

        XCTAssertTrue(floated.admissionHints.joinsDesktopTile)
        XCTAssertEqual(floated.disposition, .floating)
        XCTAssertFalse(attached.admissionHints.joinsDesktopTile)
        XCTAssertFalse(tiled.admissionHints.joinsDesktopTile)
    }

    // MARK: Real windows (AeroSpace AX dumps run through the rule engine)

    private func admission(of name: String, appHasWindowOnStrip: Bool) throws -> (WindowDecision, Bool) {
        let (dumps, _) = try AeroSpaceAxDumpLoader.load()
        let dump = try XCTUnwrap(dumps.first { $0.name == name }, name)
        let input = dump.observation.input
        let facts = WindowRuleFacts(
            appName: input.appName,
            ax: input.ax.toModel(),
            sizeConstraints: input.sizeConstraints?.toModel(),
            windowServer: input.windowServer?.toModel()
        )
        let decision = WindowRuleEngine().decision(
            for: facts,
            token: WindowToken(pid: dump.observation.tokenPid, windowId: dump.observation.tokenWindowId),
            appFullscreen: input.appFullscreen
        )
        let applied = DesktopTileAdmission.applying(
            to: decision, facts: facts, appHasWindowOnStrip: appHasWindowOnStrip
        )
        return (decision, applied.admissionHints.joinsDesktopTile)
    }

    func testSystemSettingsMainWindowJoinsTheTile() throws {
        let (decision, joins) = try admission(of: "system_settings", appHasWindowOnStrip: false)

        XCTAssertEqual(decision.disposition, .floating)
        XCTAssertTrue(joins)
        // A second System Settings window does not change that: its main window is not modal.
        XCTAssertTrue(try admission(of: "system_settings", appHasWindowOnStrip: true).1)
    }

    func testCalculatorAndAppSettingsWindowsJoinTheTile() throws {
        for name in ["calculator", "apple_mail_settings"] {
            let (decision, joins) = try admission(of: name, appHasWindowOnStrip: true)
            XCTAssertEqual(decision.disposition, .floating, name)
            XCTAssertTrue(joins, name)
        }
    }

    func testAnAlertAndAnOpenPanelStayWithTheirAppsWindow() throws {
        for name in ["ghostty_check_for_updates_2_alert", "intellij_native_open_window"] {
            let (decision, joins) = try admission(of: name, appHasWindowOnStrip: true)
            XCTAssertEqual(decision.disposition, .floating, name)
            XCTAssertFalse(joins, name)
        }
    }

    func testUnmanagedSurfacesStayUnmanaged() throws {
        for name in ["chrome_pip", "chrome_extensions_popup", "intellij_context_menu"] {
            let (decision, joins) = try admission(of: name, appHasWindowOnStrip: true)
            XCTAssertEqual(decision.disposition, .unmanaged, name)
            XCTAssertFalse(joins, name)
        }
    }
}
