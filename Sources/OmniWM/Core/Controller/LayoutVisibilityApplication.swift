// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
struct LayoutVisibilityApplication {
    private let plan: WorkspaceLayoutPlan
    private let monitor: Monitor
    private let controller: WMController
    private let refreshController: LayoutRefreshController
    private let diff: WorkspaceLayoutDiff

    private var resolvedEntries: [WindowToken: WindowState] = [:]
    private var hiddenEntries: [(entry: WindowState, side: HideSide)] = []
    private var hiddenTokens: Set<WindowToken> = []
    private var shownEntries: [(entry: WindowState, hiddenState: HiddenState?)] = []
    private var restoreEntries: [(entry: WindowState, hiddenState: HiddenState)] = []
    private var restoreTokens: Set<WindowToken> = []
    private var frameChangeByToken: [WindowToken: CGRect] = [:]

    private var deferredVisibleAXTokens: Set<WindowToken> = []
    private var frameUpdates: [AXFrameApplicationTarget] = []
    private var terminalRecoveryFrameUpdates: [AXFrameApplicationTarget] = []

    init(
        plan: WorkspaceLayoutPlan,
        monitor: Monitor,
        controller: WMController,
        refreshController: LayoutRefreshController
    ) {
        self.plan = plan
        diff = plan.diff
        self.monitor = monitor
        self.controller = controller
        self.refreshController = refreshController
    }

    mutating func execute() {
        prepareVisibility()
        prepareRestores()
        applyHiddenEntries()
        restoreHiddenEntries()
        clearShownHiddenStates()
        unsuppressVisibleWindows()
        prepareFrames()
        applyFrames()
    }

    private func applyHiddenEntries() {
        guard plan.isAnimationTick, plan.monitor.orientation == .vertical else {
            refreshController.applyLayoutTransientHides(
                hiddenEntries, monitor: monitor, isAnimationTick: plan.isAnimationTick,
                preserveWorkspaceInactive: !plan.isActiveWorkspace,
                trustsKnownFrames: plan.isSlideInFlight
            )
            return
        }
        var nativeParkEntries: [(entry: WindowState, side: HideSide)] = []
        var deferredParkEntries: [(entry: WindowState, side: HideSide)] = []
        for hidden in hiddenEntries {
            if hidden.side == AxisHideEdge.minimum.encodedHideSide,
               diff.edgeHiddenFrames[hidden.entry.token] != nil
               || controller.axManager.pendingParkFrameRequest(for: hidden.entry.windowId)?.pid == hidden.entry.pid
            {
                nativeParkEntries.append(hidden)
            } else {
                deferredParkEntries.append(hidden)
            }
        }
        refreshController.applyLayoutTransientHides(
            deferredParkEntries, monitor: monitor, isAnimationTick: true,
            preserveWorkspaceInactive: !plan.isActiveWorkspace
        )
        refreshController.applyLayoutTransientHides(
            nativeParkEntries, monitor: monitor, isAnimationTick: true,
            preserveWorkspaceInactive: !plan.isActiveWorkspace, requiresNativePark: true
        )
    }

    private mutating func prepareVisibility() {
        for change in diff.frameChanges {
            frameChangeByToken[change.token] = change.frame
        }

        for change in diff.visibilityChanges {
            switch change {
            case let .show(token):
                guard let entry = resolveEntry(for: token) else { continue }
                guard entry.layoutReason != .nativeFullscreen else { continue }
                shownEntries.append((entry, controller.workspaceManager.hiddenState(for: token)))
            case let .hide(token, side):
                hiddenTokens.insert(token)
                guard let entry = resolveEntry(for: token) else { continue }
                guard entry.layoutReason != .nativeFullscreen else { continue }
                hiddenEntries.append((entry, side))
            }
        }
    }

    private mutating func prepareRestores() {
        for restoreChange in diff.restoreChanges where !hiddenTokens.contains(restoreChange.token) {
            guard restoreTokens.insert(restoreChange.token).inserted,
                  let entry = resolveEntry(for: restoreChange.token)
            else {
                continue
            }
            guard entry.layoutReason != .nativeFullscreen else { continue }
            restoreEntries.append((entry, restoreChange.hiddenState))
        }

        for (entry, hiddenState) in shownEntries
            where !hiddenTokens.contains(entry.token)
        {
            guard let hiddenState, restoreTokens.insert(entry.token).inserted else { continue }
            restoreEntries.append((entry, hiddenState))
        }
    }

    private mutating func restoreHiddenEntries() {
        if !restoreEntries.isEmpty {
            var frameBackedLayoutTransientTokens: Set<WindowToken> = []
            frameBackedLayoutTransientTokens.reserveCapacity(restoreEntries.count)
            let restorePlans: [LayoutRefreshController.WindowPositionPlan] = restoreEntries
                .compactMap { entry, hiddenState in
                    if let plannedFrame = LayoutDiffExecutor.frameBackedLayoutTransientRestoreFrame(
                        hiddenState: hiddenState,
                        frameChange: frameChangeByToken[entry.token]
                    ) {
                        frameBackedLayoutTransientTokens.insert(entry.token)
                        return LayoutRefreshController.WindowPositionPlan(
                            entry: entry,
                            frame: plannedFrame
                        )
                    }
                    return refreshController.makeRestorePositionPlan(
                        for: entry,
                        monitor: monitor,
                        hiddenState: hiddenState
                    )
                }
            deferredVisibleAXTokens = refreshController.applyPositionPlans(
                restorePlans,
                deferringVisibleAXFor: frameBackedLayoutTransientTokens
            )

            for (entry, _) in restoreEntries {
                controller.workspaceManager.setHiddenState(nil, for: entry.token)
            }
        }
    }

    private func clearShownHiddenStates() {
        if !shownEntries.isEmpty {
            for (entry, _) in shownEntries where !restoreTokens.contains(entry.token) {
                controller.workspaceManager.setHiddenState(nil, for: entry.token)
            }
        }
    }

    private func unsuppressVisibleWindows() {
        if !restoreEntries.isEmpty || !shownEntries.isEmpty {
            var visibleJobs: [(pid: pid_t, windowId: Int)] = []
            visibleJobs.reserveCapacity(restoreEntries.count + shownEntries.count)
            var seenTokens: Set<WindowToken> = []

            for (entry, _) in restoreEntries where seenTokens.insert(entry.token).inserted {
                if entry.axRef != nil { visibleJobs.append((entry.pid, entry.windowId)) }
            }

            for (entry, _) in shownEntries where seenTokens.insert(entry.token).inserted {
                if entry.axRef != nil { visibleJobs.append((entry.pid, entry.windowId)) }
            }

            if !visibleJobs.isEmpty {
                controller.axManager.unsuppressFrameWrites(visibleJobs)
            }
        }
    }

    private mutating func resolveEntry(for token: WindowToken) -> WindowState? {
        if let cached = resolvedEntries[token] {
            return cached
        }
        guard let entry = controller.workspaceManager.entry(for: token) else {
            return nil
        }
        resolvedEntries[token] = entry
        return entry
    }
}

extension LayoutVisibilityApplication {
    private mutating func prepareFrames() {
        frameUpdates.reserveCapacity(diff.frameChanges.count)

        for change in diff.frameChanges {
            guard !hiddenTokens.contains(change.token),
                  let entry = resolveEntry(for: change.token)
            else {
                continue
            }
            guard entry.layoutReason != .nativeFullscreen else { continue }
            guard entry.axRef != nil else { continue }
            if deferredVisibleAXTokens.contains(change.token) {
                controller.axManager.markWindowActive(entry.windowId)
                controller.axManager.forceApplyNextFrame(for: entry.windowId)
            }
            prepareOrdinaryFrame(change, entry: entry)
        }
    }

    private mutating func prepareOrdinaryFrame(_ change: LayoutFrameChange, entry: WindowState) {
        guard let axRef = entry.axRef else { return }
        let forceNativeFullscreenRestoreApply = refreshController
            .consumeNativeFullscreenRestoredFrameApply(for: change.token)
        if change.forceApply {
            controller.axManager.forceApplyNextFrame(for: entry.windowId)
        }
        if forceNativeFullscreenRestoreApply {
            controller.axManager.forceApplyNextFrame(for: entry.windowId)
        }
        let frameUpdate = AXFrameApplicationTarget(
            pid: entry.pid,
            window: axRef,
            frame: change.frame,
            components: change.components
        )
        if change.allowsTerminalRecovery {
            terminalRecoveryFrameUpdates.append(frameUpdate)
        } else {
            frameUpdates.append(frameUpdate)
        }
    }

    private func applyFrames() {
        LayoutDiffExecutor.applyFrameUpdates(
            frameUpdates,
            isAnimationTick: plan.isAnimationTick,
            isInteractiveResize: plan.isInteractiveResize,
            controller: controller
        )
        refreshController.applyWorkspaceMonitorRelocationFrameUpdates(
            terminalRecoveryFrameUpdates,
            workspaceId: plan.workspaceId,
            monitorId: monitor.id,
            controller: controller
        )
    }
}
