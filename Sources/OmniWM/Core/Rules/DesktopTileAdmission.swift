// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

/// Which floating windows live in the desktop tile. Pure: decided from the rule decision, the window's facts and
/// whether its app already has a window on the strip. Membership is decided once, when the window is admitted, and
/// kept for its life: another window of the app opening or closing never moves it in or out. Only the explicit
/// float/tile toggle (a manual override, or the window leaving floating) decides again.
enum DesktopTileAdmission {
    /// A managed floating window joins the tile however it came to float (Mod+G, the apps that float, a built-in
    /// rule, or the heuristics for windows without a fullscreen button, non-standard subroles, accessory windows and
    /// panels), unless it is attached to another window. A window floated with Mod+G always joins.
    static func joinsDesktopTile(
        _ decision: WindowDecision,
        facts: WindowRuleFacts,
        appHasWindowOnStrip: Bool,
        admittedMembership: Bool? = nil
    ) -> Bool {
        guard decision.disposition == .floating else { return false }
        if case .manualOverride = decision.source { return true }
        if let admittedMembership { return admittedMembership }
        return !isAttached(facts, appHasWindowOnStrip: appHasWindowOnStrip)
    }

    /// A window that belongs to another window and stays over it, outside the tile:
    /// - a sheet (AX role or subrole `AXSheet`);
    /// - a window the WindowServer reports a parent for (`parentId`, the same fact that keeps child windows
    ///   unmanaged);
    /// - a modal window (`AXModal`: open and save panels, alerts) of an app that has another window on the strip.
    static func isAttached(_ facts: WindowRuleFacts, appHasWindowOnStrip: Bool) -> Bool {
        let sheet = kAXSheetRole as String
        if facts.ax.role == sheet || facts.ax.subrole == sheet { return true }
        if let windowServer = facts.windowServer,
           windowServer.parentId != 0,
           windowServer.parentId != windowServer.id
        {
            return true
        }
        return facts.ax.isModal == true && appHasWindowOnStrip
    }

    /// `decision` with its admission hints saying whether the window joins the tile. `admittedMembership` is the
    /// answer already stored for a window that is floating on the strip.
    static func applying(
        to decision: WindowDecision,
        facts: WindowRuleFacts,
        appHasWindowOnStrip: Bool,
        admittedMembership: Bool? = nil
    ) -> WindowDecision {
        var hints = decision.admissionHints
        hints.joinsDesktopTile = joinsDesktopTile(
            decision,
            facts: facts,
            appHasWindowOnStrip: appHasWindowOnStrip,
            admittedMembership: admittedMembership
        )
        guard hints != decision.admissionHints else { return decision }
        return WindowDecision(
            disposition: decision.disposition,
            source: decision.source,
            layoutDecisionKind: decision.layoutDecisionKind,
            ruleEffects: decision.ruleEffects,
            admissionHints: hints,
            ruleProvenance: decision.ruleProvenance,
            heuristicReasons: decision.heuristicReasons,
            deferredReason: decision.deferredReason
        )
    }
}
