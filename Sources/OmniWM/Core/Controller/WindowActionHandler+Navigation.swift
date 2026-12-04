// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WindowActionHandler {
    @discardableResult
    func navigateToWindowInternal(
        token: WindowToken,
        workspaceId: WorkspaceDescriptor.ID,
        affectedWorkspaces: Set<WorkspaceDescriptor.ID> = [],
        focusOrigin: ManagedFocusOrigin = .keyboardOrProgrammatic,
        scrollPreference: StripRest.Preference = .minimal
    ) -> Bool {
        guard let controller,
              let handle = prepareWindowNavigation(
                  token: token, workspaceId: workspaceId, scrollPreference: scrollPreference
              )
        else {
            return false
        }
        commitWindowNavigation(
            handle: handle, workspaceId: workspaceId,
            affectedWorkspaces: affectedWorkspaces, focusOrigin: focusOrigin, controller: controller
        )
        return true
    }

    func prepareOverviewSelection(handle: WindowHandle, workspaceId: WorkspaceDescriptor.ID) {
        guard let controller else { return }
        let workspaceManager = controller.workspaceManager
        guard workspaceManager.entry(for: handle)?.layoutReason == .standard else { return }
        let previousWorkspaceId = workspaceManager.monitorForWorkspace(workspaceId)
            .flatMap { workspaceManager.activeWorkspace(on: $0.id)?.id }
        guard prepareWindowNavigation(
            token: handle.id, workspaceId: workspaceId, settlesMotion: true, scrollPreference: .centre
        ) != nil else {
            return
        }
        controller.layoutRefreshController.requestImmediateRelayout(
            reason: .overviewMutation,
            affectedWorkspaceIds: Set([previousWorkspaceId, workspaceId].compactMap { $0 })
        )
    }

    private func prepareWindowNavigation(
        token: WindowToken,
        workspaceId: WorkspaceDescriptor.ID,
        settlesMotion: Bool = false,
        scrollPreference: StripRest.Preference
    ) -> WindowHandle? {
        guard let controller,
              let handle = controller.workspaceManager.handle(for: token),
              let entry = controller.workspaceManager.entry(for: token),
              entry.workspaceId == workspaceId,
              let navigationToken = navigationRoot(for: entry, controller: controller),
              !controller.workspaceManager.isWindowSuppressedByMacOS(entry.token)
        else {
            return nil
        }
        guard let engine = controller.niriEngine else { return nil }

        let currentWsId = controller.activeWorkspace()?.id

        if workspaceId != currentWsId {
            let wsName = controller.workspaceManager.descriptor(for: workspaceId)?.name ?? ""
            if let result = controller.workspaceManager.focusWorkspace(named: wsName) {
                _ = controller.workspaceManager.setInteractionMonitor(result.monitor.id)
                controller.syncMonitorsToNiriEngine()
            }
        }

        if settlesMotion {
            settleNavigationMotion(in: workspaceId, controller: controller)
        }
        prepareNiriNavigationTarget(
            navigationToken,
            workspaceId: workspaceId,
            engine: engine,
            controller: controller,
            scrollPreference: scrollPreference
        )
        return handle
    }

    private func settleNavigationMotion(in workspaceId: WorkspaceDescriptor.ID, controller: WMController) {
        controller.niriLayoutHandler.cancelAnimationMotion(for: workspaceId)
        for (displayId, animatedWorkspaceId) in controller.niriLayoutHandler.scrollAnimationByDisplay
            where animatedWorkspaceId == workspaceId
        {
            controller.layoutRefreshController.stopScrollAnimation(for: displayId)
        }
    }

    private func navigationRoot(for entry: WindowState, controller: WMController) -> WindowToken? {
        entry.token
    }

    private func prepareNiriNavigationTarget(
        _ token: WindowToken, workspaceId: WorkspaceDescriptor.ID, engine: NiriLayoutEngine, controller: WMController,
        scrollPreference: StripRest.Preference
    ) {
        var targetState = controller.workspaceManager.niriViewportState(for: workspaceId)
        if let niriWindow = engine.findNode(for: token, in: workspaceId) {
            targetState.selectedNodeId = niriWindow.id

            if engine.findColumn(containing: niriWindow, in: workspaceId) != nil,
               let monitor = controller.workspaceManager.monitor(for: workspaceId)
            {
                let gap = controller.innerGap(for: monitor)
                let workingFrame = controller.niriWorkingFrame(for: monitor)
                let orientation = FixedSettings.orientation
                controller.workspaceManager.withEngineMutationScope {
                    engine.activateWindow(niriWindow.id, in: workspaceId)
                    engine.resolvePrimaryContainerSpans(
                        in: workspaceId,
                        workingFrame: workingFrame,
                        gaps: gap,
                        orientation: orientation
                    )
                    engine.ensureProjectedSelectionVisible(
                        node: niriWindow,
                        context: .init(
                            workspaceId: workspaceId,
                            motion: .disabled,
                            workingFrame: workingFrame,
                            gaps: gap,
                            orientation: orientation
                        ),
                        state: &targetState,
                        animationConfig: nil,
                        preference: scrollPreference
                    )
                }
            }
        }

        _ = controller.workspaceManager.applySessionPatch(
            .init(
                workspaceId: workspaceId,
                viewportState: targetState,
                rememberedFocusToken: token,
                plannedSeq: controller.workspaceManager.worldSeq
            )
        )
    }

    private func commitWindowNavigation(
        handle: WindowHandle,
        workspaceId: WorkspaceDescriptor.ID,
        affectedWorkspaces: Set<WorkspaceDescriptor.ID>,
        focusOrigin: ManagedFocusOrigin,
        controller: WMController
    ) {
        let newestFocusIntentId = controller.intentLedger.newestFocusIntentId()
        let focusTarget: LayoutRefreshController.PostLayoutAction = { [weak controller] in
            guard let controller,
                  controller.activeWorkspace()?.id == workspaceId,
                  controller.workspaceManager.handle(for: handle.id) === handle,
                  controller.workspaceManager.entry(for: handle)?.workspaceId == workspaceId
            else {
                return
            }
            controller.focusWindow(handle.id, origin: focusOrigin)
        }
        let focusTargetIfStillCurrent: LayoutRefreshController.PostLayoutAction = { [weak controller] in
            guard let controller,
                  controller.intentLedger.newestFocusIntentId() == newestFocusIntentId
            else {
                return
            }
            focusTarget()
        }
        controller.layoutRefreshController.commitWorkspaceTransition(
            affectedWorkspaces: affectedWorkspaces,
            reason: .workspaceTransition,
            postLayoutGateWorkspaceIds: [workspaceId],
            postLayout: focusTarget,
            postLayoutInvalidated: focusTargetIfStillCurrent
        )
    }
}
