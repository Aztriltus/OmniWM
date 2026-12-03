// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension LayoutRefreshController {
    func buildWorkspacePlansInBatch(_ build: () -> [WorkspaceLayoutPlan]) -> [WorkspaceLayoutPlan] {
        guard let controller else { return [] }
        return controller.withRuntimeFrameJobCancellationSuppressed {
            controller.workspaceManager.withBatchedLayoutBuild(build)
        }
    }

    func buildRelayoutEffectPlan(
        useScrollAnimationPath: Bool,
        recoverFocus: Bool,
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>,
        emptyScopeUsesActiveWorkspaces: Bool = true
    ) -> EffectPlan {
        guard let controller else { return .init() }

        let activeWorkspaceIds = currentActiveWorkspaceIds()
        let layoutWorkspaceIds = affectedWorkspaceIds.isEmpty && emptyScopeUsesActiveWorkspaces
            ? activeWorkspaceIds
            : liveLayoutWorkspaceIds(affectedWorkspaceIds, controller: controller)
        if !affectedWorkspaceIds.isEmpty || !emptyScopeUsesActiveWorkspaces,
           layoutWorkspaceIds.isEmpty
        {
            var effects = EffectPlanEffects()
            effects.visibility = .init()
            return EffectPlan(effects: effects)
        }
        let niriWorkspaces = existingLayoutWorkspaces(layoutWorkspaceIds)

        let workspacePlans = buildWorkspacePlansInBatch {
            var plans: [WorkspaceLayoutPlan] = []
            plans.reserveCapacity(niriWorkspaces.count)
            if !niriWorkspaces.isEmpty {
                plans.append(contentsOf: self.niriHandler.layoutWithNiriEngine(
                    activeWorkspaces: niriWorkspaces,
                    useScrollAnimationPath: useScrollAnimationPath
                ))
            }
            return plans
        }

        var effects = EffectPlanEffects()
        effects.visibility = .init()

        if recoverFocus,
           let focusedWorkspaceId = controller.activeWorkspace()?.id,
           !controller.workspaceManager.hasPendingNativeFullscreenTransition(in: focusedWorkspaceId),
           !controller.shouldSuppressManagedFocusRecovery,
           layoutWorkspaceIds.contains(focusedWorkspaceId)
        {
            effects.focusValidationWorkspaceIds = [focusedWorkspaceId]
        }

        return EffectPlan(workspacePlans: workspacePlans, effects: effects)
    }

    func buildWindowRemovalEffectPlan(
        payloads: [WindowRemovalPayload]
    ) -> EffectPlan {
        guard let controller else { return .init() }

        var focusedWorkspacesToRecover: Set<WorkspaceDescriptor.ID> = []
        var workspacesAllowingPreferredRecovery: Set<WorkspaceDescriptor.ID> = []
        let niriRemovalSeeds = makeNiriRemovalSeeds(from: payloads)

        for payload in payloads {
            if payload.shouldRecoverFocus {
                focusedWorkspacesToRecover.insert(payload.workspaceId)
            }
            if payload.allowsPreferredRecoveryToken {
                workspacesAllowingPreferredRecovery.insert(payload.workspaceId)
            }
        }

        let workspacePlans = buildWorkspacePlansInBatch {
            var plans: [WorkspaceLayoutPlan] = []
            plans.reserveCapacity(niriRemovalSeeds.count)
            if !niriRemovalSeeds.isEmpty {
                plans.append(contentsOf: self.niriHandler.layoutWithNiriEngine(
                    activeWorkspaces: Set(niriRemovalSeeds.keys),
                    useScrollAnimationPath: true,
                    removalSeeds: niriRemovalSeeds
                ))
            }
            return plans
        }

        let effects = windowRemovalFocusEffects(
            workspacePlans: workspacePlans,
            focusedWorkspacesToRecover: focusedWorkspacesToRecover,
            workspacesAllowingPreferredRecovery: workspacesAllowingPreferredRecovery,
            controller: controller
        )

        return EffectPlan(workspacePlans: workspacePlans, effects: effects)
    }

    func existingLayoutWorkspaces(_ workspaces: Set<WorkspaceDescriptor.ID>) -> Set<WorkspaceDescriptor.ID> {
        guard let controller else { return [] }
        return workspaces.filter { controller.workspaceManager.descriptor(for: $0) != nil }
    }

    func liveLayoutWorkspaceIds(
        _ workspaceIds: Set<WorkspaceDescriptor.ID>,
        controller: WMController
    ) -> Set<WorkspaceDescriptor.ID> {
        var liveWorkspaceIds: Set<WorkspaceDescriptor.ID> = []
        liveWorkspaceIds.reserveCapacity(workspaceIds.count)
        for workspaceId in workspaceIds
            where controller.workspaceManager.descriptor(for: workspaceId) != nil
            && controller.workspaceManager.monitor(for: workspaceId) != nil
        {
            liveWorkspaceIds.insert(workspaceId)
        }
        return liveWorkspaceIds
    }

    func currentActiveWorkspaceIds() -> Set<WorkspaceDescriptor.ID> {
        guard let controller else { return [] }

        var activeWorkspaceIds: Set<WorkspaceDescriptor.ID> = []
        for monitor in controller.workspaceManager.monitors {
            if let workspace = controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id) {
                activeWorkspaceIds.insert(workspace.id)
            }
        }
        return activeWorkspaceIds
    }

    func buildVisibilityEffectPlan(
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>,
        recoverFocus: Bool
    ) -> EffectPlan {
        buildRelayoutEffectPlan(
            useScrollAnimationPath: false,
            recoverFocus: recoverFocus,
            affectedWorkspaceIds: affectedWorkspaceIds,
            emptyScopeUsesActiveWorkspaces: false
        )
    }

    private func windowRemovalFocusEffects(
        workspacePlans: [WorkspaceLayoutPlan],
        focusedWorkspacesToRecover: Set<WorkspaceDescriptor.ID>,
        workspacesAllowingPreferredRecovery: Set<WorkspaceDescriptor.ID>,
        controller: WMController
    ) -> EffectPlanEffects {
        let activeWorkspaceIds = currentActiveWorkspaceIds()
        let focusValidationWorkspaceIds = focusedWorkspacesToRecover
            .intersection(activeWorkspaceIds)
            .filter {
                !controller.workspaceManager.hasPendingNativeFullscreenTransition(in: $0)
                    && !controller.shouldSuppressManagedFocusRecovery
            }
            .sorted { $0.uuidString < $1.uuidString }

        let focusValidationPreferredTokens = workspacePlans.reduce(
            into: [WorkspaceDescriptor.ID: WindowToken]()
        ) { result, plan in
            guard let rememberedFocusToken = plan.sessionPatch.rememberedFocusToken,
                  focusValidationWorkspaceIds.contains(plan.workspaceId),
                  workspacesAllowingPreferredRecovery.contains(plan.workspaceId)
            else {
                return
            }
            result[plan.workspaceId] = rememberedFocusToken
        }

        var effects = EffectPlanEffects()
        effects.visibility = .init()

        effects.focusValidationWorkspaceIds = focusValidationWorkspaceIds
        effects.focusValidationPreferredTokens = focusValidationPreferredTokens

        return effects
    }
}
