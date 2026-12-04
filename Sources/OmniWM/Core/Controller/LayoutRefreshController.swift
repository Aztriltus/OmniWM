// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

@MainActor final class LayoutRefreshController: NSObject {
    typealias PostLayoutAction = @MainActor () -> Void

    weak var controller: WMController?
    static let hiddenWindowEdgeRevealEpsilon: CGFloat = 1.0

    enum HideReason {
        case workspaceInactive
        case layoutTransient
    }

    var layoutState = LayoutRefreshState()
    var carriedWindowDrawStamp: CarriedWindowDrawStamp?
    private var layoutBuildMetrics = LayoutBuildMetrics()
    var displayTickMetrics = DisplayTickMetrics()
    var performanceCounters: PerformanceCounters?
    var displayLinkActivationForTests: ((CGDirectDisplayID) -> Bool)?
    var screenParametersHandledForTests: (() -> Void)?
    var displayLinkCreationAllowedForTests: ((CGDirectDisplayID) -> Bool)?
    var activeDisplayLinkCountForTests: (() -> Int)?
    var fullRescanEnumerationSnapshotForTests: AXManager.FullRescanEnumerationSnapshot?
    private var activeFrameContext: LayoutRefreshFrameContext?
    var closingAnimationIdsByObjectId: [ObjectIdentifier: UUID] = [:]
    var lastSubmittedClosingFramesByAnimationId: [UUID: CGRect] = [:]
    var nativeFullscreenRestoredFrameApplyTokens: Set<WindowToken> = []
    var steamBootstrapForPID = SteamUpdaterWindow.bootstrap(for:)
    var steamUpdaterWindow: SteamUpdaterWindow?
    var pendingSteamUpdaterRestoration: (updater: SteamUpdaterWindow, task: Task<Void, Never>?)?

    var fastFrameProvider: (WindowToken, AXWindowRef) -> CGRect? = { _, axRef in
        AXWindowService.framePreferFast(axRef)
    }

    var nativeSpaceWindowInventoryProvider: (Set<UInt64>) -> NativeSpaceWindowInventoryResult = {
        SkyLight.shared.nativeSpaceWindowInventory(spaceIds: $0)
    }

    var windowBoundsProvider: ([UInt32]) -> [UInt32: CGRect] = { SkyLight.shared.getWindowBounds($0) }

    /// While an Overview open or close runs, frames come from the app's own record before the window server
    /// (`LayoutFrameReadPolicy`).
    var frameReadPolicy: LayoutFrameReadPolicy {
        LayoutFrameReadPolicy(duringTransition: controller?.isTransitionQuiet == true)
    }

    func primeFrames(for targets: [HideTarget], skipping isKnown: (WindowState) -> Bool) {
        let readBounds = windowBoundsProvider
        activeFrameContext?.prime(targets, skipping: isKnown) { windowIds in
            OverviewMainThreadProfiler.shared.measure(.layoutFrameRead) { readBounds(windowIds) }
        }
    }

    func fastFrame(for token: WindowToken, axRef: AXWindowRef?) -> CGRect? {
        guard let axRef else { return nil }
        let known = frameReadPolicy.duringTransition ? controller?.axManager.knownFrame(for: token.windowId) : nil
        return frameReadPolicy.frame(known: known) {
            OverviewMainThreadProfiler.shared.measure(.layoutFrameRead) {
                activeFrameContext?.fastFrame(for: token, axRef: axRef) ?? fastFrameProvider(token, axRef)
            }
        }
    }

    private(set) lazy var niriHandler = NiriLayoutHandler(controller: controller)
    private(set) lazy var diffExecutor = LayoutDiffExecutor(refreshController: self)

    var isDiscoveryInProgress: Bool {
        layoutState.activeFullEnumerationCount > 0
    }

    init(controller: WMController) {
        self.controller = controller
        super.init()
    }

    func executeEffectPlan(_ plan: EffectPlan, generation: UInt64) -> Bool {
        guard let controller else { return false }
        guard isCurrentRefreshGeneration(generation) else { return false }

        activeFrameContext = LayoutRefreshFrameContext()
        defer { activeFrameContext = nil }

        applyEffectPlan(plan, controller: controller)

        return true
    }

    func resetState() {
        retireSteamUpdaterWindow()
        layoutState.activeRefreshTask?.cancel()
        layoutState.activeRefreshTask = nil
        layoutState.pendingDebounceTask?.cancel()
        layoutState.pendingDebounceTask = nil
        layoutState.missingConfirmationTask?.cancel()
        layoutState.missingConfirmationTask = nil
        layoutState.pendingMissingConfirmationScope = nil
        layoutState.consecutiveMissCountByHandle.removeAll(keepingCapacity: true)
        layoutState.inventoryStabilityBarrierActive = false
        layoutState.inventoryStabilityHoldFullRescans = false
        layoutState.inventoryStabilityHeldFullRescan = nil
        layoutState.trailingAuditTask?.cancel()
        layoutState.trailingAuditTask = nil
        layoutState.activeRefresh = nil
        layoutState.pendingRefresh = nil
        layoutState.isRefreshSuspendedForLockScreen = false
        layoutState.isAwaitingPostUnlockTopologySample = false
        layoutState.didExecuteEffectPlan = false
        layoutState.refreshGeneration &+= 1
        nativeFullscreenRestoredFrameApplyTokens.removeAll()

        resetDisplayLinkAndAnimationState()

        controller?.axManager.clearInactiveWorkspaceWindows()
        layoutState.backingScaleByDisplay = nil

        if let observer = layoutState.screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            layoutState.screenChangeObserver = nil
        }
    }

    func layoutBuildMetricsDump() -> String {
        layoutBuildMetrics.dump()
    }

    func recordScrollBuild(seconds: Double, workspaceCount: Int, windowCount: Int) {
        recordLayoutBuild(
            seconds: seconds,
            route: .scrollTick,
            workspaceCount: workspaceCount,
            windowCount: windowCount
        )
    }
}

extension LayoutRefreshController {
    func recordLayoutBuild(seconds: Double, route: LayoutBuildMetrics.Route, workspaceCount: Int, windowCount: Int) {
        layoutBuildMetrics.recordBuild(
            seconds: seconds,
            route: route,
            workspaceCount: workspaceCount,
            windowCount: windowCount
        )
    }

    func recordCompletedLayoutCycle() {
        layoutBuildMetrics.recordCompletedCycle()
    }

}

extension LayoutRefreshController {
    var isRefreshQueued: Bool {
        layoutState.activeRefresh != nil || layoutState.pendingRefresh != nil || layoutState.pendingDebounceTask != nil
    }
}

extension LayoutRefreshController {
    func applyLayoutMutations(_ plan: WorkspaceLayoutPlan, controller: WMController) {
        controller.withRuntimeFrameJobCancellationSuppressed {
            if plan.sessionPatch.viewportState != nil || plan.sessionPatch.rememberedFocusToken != nil {
                controller.workspaceManager.applySessionPatch(plan.sessionPatch)
            }
            diffExecutor.execute(plan, controller: controller)
            controller.workspaceManager.setNiriRestorePlacements(plan.niriRestorePlacements)
        }
    }
}
