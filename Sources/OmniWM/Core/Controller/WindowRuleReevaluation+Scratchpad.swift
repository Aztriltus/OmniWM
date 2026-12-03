// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WindowRuleReevaluation {
    func evaluate(
        _ token: WindowToken,
        axRef: AXWindowRef,
        windowInfo: WindowServerInfo?,
        windowServerLookupAttempted: Bool
    ) -> WMController.WindowDecisionEvaluation {
        controller.evaluateWindowDisposition(
            axRef: axRef,
            pid: token.pid,
            windowInfo: windowInfo,
            windowServerLookupAttempted: windowServerLookupAttempted
        )
    }

    func scratchpadArrival(for window: RuleReevaluationWindow) -> ScratchpadJoinArrival? {
        if let scratchpadAdmission = window.scratchpadAdmission {
            return controller.axEventHandler.scratchpadJoinArrival(
                window.token,
                in: scratchpadAdmission.index,
                canCountAsFocused: !window.evaluation.appFullscreen
            )
        }
        guard context == .explicitRuleApply else { return nil }
        return .quiet(previousFocusToken: controller.workspaceManager.selectedManagedToken)
    }

    func applyScratchpadDestination(_ window: RuleReevaluationWindow, arrival: ScratchpadJoinArrival?) {
        guard let arrival else { return }
        if let scratchpadAdmission = window.scratchpadAdmission {
            controller.joinScratchpadOnAdmission(
                window.token,
                scratchpadAdmission,
                observedFrame: window.admission.geometry?.frame,
                appFullscreen: window.evaluation.appFullscreen,
                arrival: arrival
            )
            return
        }
        guard context == .explicitRuleApply,
              window.existingEntry != nil,
              window.evaluation.decision.isResolved,
              let index = window.evaluation.decision.admissionHints.scratchpad
        else {
            return
        }
        controller.ensureScratchpadMembership(
            window.token,
            in: index,
            observedFrame: WindowAdmissionGeometryEvidence.usableAppKitFrame(
                fromWindowServer: window.evaluation.facts.windowServer?.frame
            ),
            arrival: arrival
        )
    }
}
