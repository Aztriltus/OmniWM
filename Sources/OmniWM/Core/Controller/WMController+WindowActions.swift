// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WMController {
    func closeFocusedWindow() -> ExternalCommandResult {
        guard let token = focusedManagedTokenForCommand(),
              let handle = workspaceManager.handle(for: token)
        else { return .notFound }
        return windowActionHandler.closeWindow(handle: handle) ? .executed : .windowActionFailed
    }

    func toggleFocusedWindowFloating() -> ExternalCommandResult {
        guard let token = focusedManagedTokenForCommand() else { return .notFound }
        return toggleWindowFloating(token)
    }

    @discardableResult
    func toggleWindowFloating(
        _ token: WindowToken,
        preferredMonitor: Monitor? = nil,
        arrivesQuietly: Bool = false
    ) -> ExternalCommandResult {
        guard let entry = workspaceManager.entry(for: token) else { return .notFound }
        guard entry.target != .steamUpdater else { return .noChange }

        let nextOverride: ManualWindowOverride?
        if workspaceManager.manualLayoutOverride(for: token) != nil {
            nextOverride = nil
        } else {
            nextOverride = entry.mode == .tiling ? .forceFloat : .forceTile
        }

        applyManagedWindowOverride(
            nextOverride,
            for: token,
            entry: entry,
            preferredMonitor: preferredMonitor,
            arrivesQuietly: arrivesQuietly
        )
        return .executed
    }

    func applyManagedWindowOverride(
        _ override: ManualWindowOverride?,
        for token: WindowToken,
        entry: WindowState,
        preferredMonitor: Monitor? = nil,
        arrivesQuietly: Bool = false
    ) {
        workspaceManager.setManualLayoutOverride(override, for: token)
        let entry = workspaceManager.entry(for: token) ?? entry
        guard let axRef = entry.axRef else { return }
        let evaluation = evaluateWindowDisposition(
            axRef: axRef,
            pid: token.pid
        )
        guard let requestedMode = trackedModeForLifecycle(
            decision: evaluation.decision,
            existingEntry: entry
        ) else {
            workspaceManager.quietArrivalTokens.remove(token)
            axEventHandler.cancelTrackedTilingPromotionRetry(windowId: token.windowId)
            axEventHandler.retireManagedWindowAfterDecisionRejection(entry)
            return
        }
        let admission = resolveWindowAdmission(
            evaluation: evaluation,
            axRef: axRef,
            requestedMode: requestedMode,
            existingMode: entry.mode
        )
        if (admission?.mode ?? requestedMode) == .tiling, arrivesQuietly, entry.mode != .tiling {
            workspaceManager.quietArrivalTokens.insert(token)
        } else {
            workspaceManager.quietArrivalTokens.remove(token)
        }
        guard let admission else {
            axEventHandler.scheduleTrackedTilingPromotionRetry(token: token, axRef: axRef, reason: .degenerateGeometry)
            return
        }
        if evaluation.decision.disposition != .undecided {
            workspaceManager.updateAdmissionHints(evaluation.decision.admissionHints, for: token)
        }

        _ = transitionWindowMode(
            for: token,
            to: admission.mode,
            preferredMonitor: preferredMonitor ?? monitorForInteraction(),
            applyFloatingFrame: true,
            observedFrame: admission.geometry?.frame
        )
        finishWindowOverrideTracking(token)
        layoutRefreshController.requestRelayout(
            reason: .windowRuleReevaluation,
            affectedWorkspaceIds: [entry.workspaceId]
        )
    }

    private func finishWindowOverrideTracking(_ token: WindowToken) {
        if let windowId = UInt32(exactly: token.windowId) {
            axEventHandler.finishAdmissionRetryAfterTracking(windowId: windowId)
        }
    }

    @discardableResult
    func raiseAllFloatingWindows() -> ExternalCommandResult {
        windowActionHandler.raiseAllFloatingWindows()
    }

    func toggleFloatingFocus() -> ExternalCommandResult {
        windowActionHandler.toggleFloatingFocus()
    }

    @discardableResult
    func restoreVisibleWorkspaceInactiveFloatingWindows() -> Int {
        layoutRefreshController.restoreWorkspaceInactiveFloatingWindows(
            activeWorkspaceIds: workspaceManager.visibleWorkspaceIds()
        )
    }

}
