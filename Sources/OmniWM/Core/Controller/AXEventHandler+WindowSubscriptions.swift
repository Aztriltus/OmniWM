// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
extension AXEventHandler {
    func retainPreparedWindowSubscription(_ windowId: UInt32) {
        preparedWindowSubscriptionRetainCounts[windowId, default: 0] += 1
        noteWindowSubscriptionIdentityChanged()
    }

    @discardableResult
    func releasePreparedWindowSubscription(_ windowId: UInt32) -> Bool {
        guard let count = preparedWindowSubscriptionRetainCounts[windowId] else { return false }
        if count == 1 {
            preparedWindowSubscriptionRetainCounts.removeValue(forKey: windowId)
        } else {
            preparedWindowSubscriptionRetainCounts[windowId] = count - 1
        }
        noteWindowSubscriptionIdentityChanged()
        return true
    }

    @discardableResult
    func releasePreparedWindowSubscriptions(
        _ windowId: UInt32,
        count: Int
    ) -> Bool {
        guard count > 0 else { return false }
        let retainedCount = preparedWindowSubscriptionRetainCounts[windowId] ?? 0
        assert(retainedCount >= count)
        if retainedCount <= count {
            preparedWindowSubscriptionRetainCounts.removeValue(forKey: windowId)
        } else {
            preparedWindowSubscriptionRetainCounts[windowId] = retainedCount - count
        }
        noteWindowSubscriptionIdentityChanged()
        return true
    }

    func releasePreparedWindowSubscriptions(_ windowIds: [UInt32]) {
        guard !windowIds.isEmpty else { return }
        var changed = false
        for windowId in windowIds {
            guard let count = preparedWindowSubscriptionRetainCounts[windowId] else { continue }
            changed = true
            if count == 1 {
                preparedWindowSubscriptionRetainCounts.removeValue(forKey: windowId)
            } else {
                preparedWindowSubscriptionRetainCounts[windowId] = count - 1
            }
        }
        guard changed else { return }
        noteWindowSubscriptionIdentityChanged()
    }

    func noteManagedWindowSubscriptionIdentityChanged() {
        noteWindowSubscriptionIdentityChanged()
    }

    func beginWindowSubscriptionIdentityTransition() {
        windowSubscriptionIdentityRevision &+= 1
    }

    func desiredWindowSubscriptionIds() -> [UInt32] {
        guard let controller else { return [] }
        let entries = controller.workspaceManager.allEntries()
        var ids = Set(preparedWindowSubscriptionRetainCounts.keys)
        ids.reserveCapacity(ids.count + entries.count)
        for entry in entries {
            if let windowId = UInt32(exactly: entry.windowId) {
                ids.insert(windowId)
            }
        }
        return ids.sorted()
    }

    /// Sends the complete set now when it or its identity revision changed since the last success. Callers that react
    /// to events go through `requestWindowSubscriptionRefresh`, which gathers and defers.
    func refreshWindowSubscriptions() {
        let desiredIds = desiredWindowSubscriptionIds()
        guard !desiredIds.isEmpty else { return }
        guard desiredIds != lastSuccessfulWindowSubscriptionIds
            || lastSuccessfulWindowSubscriptionRevision != windowSubscriptionIdentityRevision
        else {
            return
        }
        guard lastWindowSubscriptionFailureRevision != windowSubscriptionIdentityRevision else { return }

        let subscribed = OverviewMainThreadProfiler.shared.measure(.windowSubscription) {
            subscribeToWindows(desiredIds)
        }
        guard subscribed else {
            lastWindowSubscriptionFailureRevision = windowSubscriptionIdentityRevision
            FallbackFiringRecorder.shared.note(.skylight, "windowSubscriptionFailed")
            DiagnosticsEventRecorder.shared.recordLifecycle(
                name: "cgs.windowSubscription.failed.\(desiredIds.count)"
            )
            return
        }

        lastSuccessfulWindowSubscriptionIds = desiredIds
        lastSuccessfulWindowSubscriptionRevision = windowSubscriptionIdentityRevision
        lastWindowSubscriptionFailureRevision = nil
        DiagnosticsEventRecorder.shared.recordLifecycle(
            name: "cgs.windowSubscription.succeeded.\(desiredIds.count)"
        )
    }

    /// A refresh now, at the end of the intake drain delivering the current events, or after the Overview transition
    /// running now (`WindowSubscriptionRefreshGate`).
    func requestWindowSubscriptionRefresh() {
        guard windowSubscriptionGate.request() == .submitNow else { return }
        refreshWindowSubscriptions()
    }

    func beginWindowSubscriptionBatch() {
        windowSubscriptionGate.beginBatch()
    }

    func endWindowSubscriptionBatch() {
        if windowSubscriptionGate.endBatch() { refreshWindowSubscriptions() }
    }

    func beginWindowSubscriptionQuiet() {
        windowSubscriptionGate.beginQuiet()
    }

    func endWindowSubscriptionQuiet() {
        if windowSubscriptionGate.endQuiet() { refreshWindowSubscriptions() }
    }

    /// Whether a window-server create, destroy or close of `windowId` can change the subscription. This app's own
    /// windows are found locally (`NSApp.window(withWindowNumber:)`), with no window-server call.
    func windowEventConcernsSubscription(_ windowId: UInt32) -> Bool {
        WindowSubscriptionRefreshGate.concernsSubscription(
            isOwnWindow: isOwnAppKitWindow(windowId),
            isSubmitted: lastSuccessfulWindowSubscriptionIds.contains(windowId),
            isTrackedOrPrepared: preparedWindowSubscriptionRetainCounts[windowId] != nil
                || controller?.workspaceManager.entry(forWindowId: Int(windowId)) != nil
        )
    }

    func isOwnAppKitWindow(_ windowId: UInt32) -> Bool {
        guard let app = NSApp else { return false }
        return app.window(withWindowNumber: Int(windowId)) != nil
    }

    private func noteWindowSubscriptionIdentityChanged() {
        windowSubscriptionIdentityRevision &+= 1
        requestWindowSubscriptionRefresh()
    }
}
