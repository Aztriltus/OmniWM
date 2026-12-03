// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// Which floating windows live in the desktop tile. Pure: decided from the rule decision and the window's facts.
enum DesktopTileAdmission {
    /// A floating window joins the tile when the user floated it:
    /// - by Mod+G (a manual float override), or
    /// - by listing its app in the apps that float (a user rule whose layout is float), and the window is one the
    ///   rule engine's own heuristic would otherwise tile: a standard, resizable window with a fullscreen button,
    ///   not modal.
    /// Everything else that floats (dialogs, sheets, panels, utility windows, accessory surfaces) floats on its own
    /// and stays over the window it belongs to.
    static func joinsDesktopTile(_ decision: WindowDecision, facts: WindowRuleFacts) -> Bool {
        guard decision.disposition == .floating else { return false }
        switch decision.source {
        case .manualOverride:
            return true
        case .userRule:
            guard decision.ruleProvenance.layout != nil, facts.ax.isModal != true else { return false }
            return AXWindowService.heuristicDisposition(for: facts.ax).disposition == .managed
        case .builtInRule,
             .heuristic:
            return false
        }
    }

    /// `decision` with its admission hints saying whether the window joins the tile.
    static func applying(to decision: WindowDecision, facts: WindowRuleFacts) -> WindowDecision {
        var hints = decision.admissionHints
        hints.joinsDesktopTile = joinsDesktopTile(decision, facts: facts)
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
