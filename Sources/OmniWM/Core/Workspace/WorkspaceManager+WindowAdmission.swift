// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension WorkspaceManager {
    @discardableResult
    func addWindow(
        _ ax: AXWindowRef,
        pid: pid_t,
        windowId: Int,
        to defaultWorkspace: WorkspaceDescriptor.ID,
        mode: TrackedWindowMode = .tiling,
        ruleEffects: ManagedWindowRuleEffects = .none,
        admissionHints: ManagedWindowAdmissionHints = .none,
        lifetimeAuthority: ManagedWindowLifetimeAuthority = .axTopLevelInventory,
        allowsNativeFocusAdoption: Bool = true,
        isMinimized: Bool = false,
        managedReplacementMetadata: consuming ManagedReplacementMetadata? = nil
    ) -> WindowToken {
        let token = WindowToken(pid: pid, windowId: windowId)
        if let existingEntry = windowQueries.entry(forWindowId: windowId), existingEntry.token != token {
            Log.reconcile.fault(
                "WorkspaceManager rejected duplicate windowId=\(windowId) existing=\(existingEntry.pid):\(existingEntry.windowId) proposed=\(pid):\(windowId)"
            )
            return existingEntry.token
        }
        let existingIsAX = windowQueries.withEntry(token) { $0.axRef != nil }
        guard existingIsAX != false else { return token }
        let workspace = defaultWorkspace
        let adoptNativeFocus = allowsNativeFocusAdoption
            && !isMinimized
            && existingIsAX == nil
            && nativeFullscreenRecord(for: token) == nil
            && focusSessionSnapshot.pendingManagedFocus == .empty
            && focusSessionSnapshot.nativeFocusOwner.externalToken == token
        if let originalToken = nativeFullscreenOriginalToken(forCurrentToken: token),
           var record = nativeFullscreenRecordsByOriginalToken[originalToken],
           record.currentToken == token,
           record.workspaceId != workspace
        {
            record.workspaceId = workspace
            upsertNativeFullscreenRecord(record)
        }
        let txn = recordReconcileEvent(
            .windowAdmitted(
                token: token,
                workspaceId: workspace,
                monitorId: monitorId(for: workspace),
                mode: mode,
                axRef: ax,
                ruleEffects: ruleEffects,
                admissionHints: admissionHints,
                lifetimeAuthority: lifetimeAuthority,
                adoptNativeFocus: adoptNativeFocus,
                managedReplacementMetadata: managedReplacementMetadata,
                source: .workspaceManager
            )
        )
        finishWindowAdmission(token, isMinimized: isMinimized, changedFocus: txn.plan.focusSession != nil)
        return token
    }

    private func finishWindowAdmission(_ token: WindowToken, isMinimized: Bool, changedFocus: Bool) {
        if isMinimized {
            _ = setWindowMinimized(true, token: token, source: .workspaceManager)
        }
        publishNativeWindowPresence(token)
        if changedFocus {
            notifySessionStateChanged()
            drainPendingRuntimeMonitorOverrideClears()
        }
    }

    private func publishNativeWindowPresence(_ token: WindowToken) {
        onRuleShortcutFactsChanged?(token)
        if let handle = windowQueries.handle(for: token) {
            onWindowPresenceObserved?(handle)
        }
    }

    func addSteamUpdaterWindow(
        _ token: WindowToken,
        to workspace: WorkspaceDescriptor.ID,
        frame: CGRect
    ) -> Bool {
        guard windowQueries.entry(forWindowId: token.windowId) == nil else { return false }
        recordReconcileEvent(
            .windowAdmitted(
                token: token,
                workspaceId: workspace,
                monitorId: monitorId(for: workspace),
                mode: .floating,
                target: .steamUpdater,
                ruleEffects: .none,
                admissionHints: .none,
                lifetimeAuthority: .directLifecycle,
                adoptNativeFocus: false,
                managedReplacementMetadata: nil,
                source: .workspaceManager,
                initialFrame: frame
            )
        )
        finishWindowAdmission(token, isMinimized: false, changedFocus: false)
        return true
    }

    @discardableResult
    func promoteLifetimeAuthorityForObservedTopLevelWindows(_ tokens: Set<WindowToken>) -> Bool {
        var promotableTokens: Set<WindowToken> = []
        for token in tokens where windowQueries.withEntry(token, {
            $0.lifetimeAuthority == .directLifecycle && $0.axRef != nil
        }) == true {
            promotableTokens.insert(token)
        }
        guard !promotableTokens.isEmpty else { return false }
        recordReconcileEvent(
            .topLevelInventoryObserved(
                tokens: promotableTokens,
                source: .workspaceManager
            )
        )
        return true
    }

    @discardableResult
    func rekeyWindow(
        from oldToken: WindowToken,
        to newToken: WindowToken,
        newAXRef: AXWindowRef,
        managedReplacementMetadata: ManagedReplacementMetadata? = nil
    ) -> WindowState? {
        guard let existingEntry = windowQueries.entry(for: oldToken),
              existingEntry.axRef != nil,
              oldToken == newToken || windowQueries.entry(for: newToken) == nil
        else {
            return nil
        }
        if oldToken != newToken,
           let collision = windowQueries.entry(forWindowId: newToken.windowId),
           collision.token != oldToken
        {
            return nil
        }

        if let originalToken = nativeFullscreenOriginalToken(forCurrentToken: oldToken),
           var record = nativeFullscreenRecordsByOriginalToken[originalToken]
        {
            record.currentToken = newToken
            record.workspaceId = existingEntry.workspaceId
            upsertNativeFullscreenRecord(record)
        }

        let previousFocus = focusSessionSnapshot
        recordReconcileEvent(
            .windowRekeyed(
                from: oldToken,
                to: newToken,
                workspaceId: existingEntry.workspaceId,
                monitorId: monitorId(for: existingEntry.workspaceId),
                reason: managedReplacementMetadata == nil ? .manualRekey : .managedReplacement,
                newAXRef: newAXRef,
                managedReplacementMetadata: managedReplacementMetadata,
                source: .workspaceManager
            )
        )

        if oldToken != newToken { onRuleShortcutFactsChanged?(oldToken) }
        onRuleShortcutFactsChanged?(newToken)
        let focusChanged = auxiliaryFocusStateChanged(from: previousFocus)
        if focusChanged {
            notifySessionStateChanged()
        }

        return windowQueries.entry(for: newToken)
    }
}
