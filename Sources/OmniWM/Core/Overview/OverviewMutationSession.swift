// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewMutationSession {
    private weak var wmController: WMController?
    private weak var overview: OverviewController?
    private let projection: OverviewViewportProjection
    private let windowFacts: OverviewWindowFacts
    private let structuralActions: OverviewStructuralActions
    private var projectionMutationGeneration: UInt64 = 0
    private var pendingProjectionWorkspaceIds: Set<WorkspaceDescriptor.ID> = []

    private var state: OverviewState {
        overview?.state ?? .closed
    }

    init(
        wmController: WMController,
        projection: OverviewViewportProjection,
        windowFacts: OverviewWindowFacts,
        structuralActions: OverviewStructuralActions
    ) {
        self.wmController = wmController
        self.projection = projection
        self.windowFacts = windowFacts
        self.structuralActions = structuralActions
    }

    func connect(overview: OverviewController) {
        self.overview = overview
    }

    func reset() {
        projectionMutationGeneration &+= 1
        pendingProjectionWorkspaceIds.removeAll(keepingCapacity: true)
    }

    func completeStructuralMutation(_ mutation: StructuralMutation, floatingPlacement: CGRect? = nil) {
        guard let wmController, activateStructuralDestination(mutation) else { return }
        if let floatingPlacement {
            wmController.placeFloatingWindow(mutation.selectedHandle, frame: floatingPlacement)
        }
        let projectionGeneration = beginProjectionMutation(
            affectedWorkspaceIds: projectionWorkspaceIds(for: mutation)
        )

        wmController.layoutRefreshController.requestImmediateRelayout(
            reason: .overviewMutation,
            affectedWorkspaceIds: mutation.affectedWorkspaceIds,
            postLayout: { [weak self] in
                self?.finishStructuralMutation(mutation, projectionGeneration: projectionGeneration)
            },
            postLayoutInvalidated: { [weak self] in
                self?.finishStructuralMutation(
                    mutation,
                    projectionGeneration: projectionGeneration,
                    update: .immediate
                )
            }
        )
        if let scrollWorkspaceId = mutation.scrollWorkspaceId {
            wmController.layoutRefreshController.startScrollAnimation(for: scrollWorkspaceId)
        }
    }

    /// The desktop tile was moved like a column: the windows are laid out again, then Overview follows.
    func completeColumnMove(in workspaceId: WorkspaceDescriptor.ID) {
        guard let wmController else { return }
        let projectionGeneration = beginProjectionMutation(affectedWorkspaceIds: [workspaceId])
        let finish: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, projectionMutationGeneration == projectionGeneration else { return }
            let affected = pendingProjectionWorkspaceIds
            pendingProjectionWorkspaceIds.removeAll(keepingCapacity: true)
            overview?.refreshCachedOverviewProjection(
                affectedWorkspaceIds: affected, preservingViewport: true, update: .structural
            )
        }
        wmController.layoutRefreshController.requestImmediateRelayout(
            reason: .overviewMutation,
            affectedWorkspaceIds: [workspaceId],
            postLayout: finish,
            postLayoutInvalidated: finish
        )
    }

    private func beginProjectionMutation(
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>
    ) -> UInt64 {
        pendingProjectionWorkspaceIds.formUnion(affectedWorkspaceIds)
        projectionMutationGeneration &+= 1
        return projectionMutationGeneration
    }

    private func finishStructuralMutation(
        _ mutation: StructuralMutation,
        projectionGeneration: UInt64,
        update: OverviewLayoutUpdate = .structural
    ) {
        guard projectionMutationGeneration == projectionGeneration else { return }
        synchronizeStructuralSelection(mutation)
        pendingProjectionWorkspaceIds.formUnion(projectionWorkspaceIds(for: mutation))
        let affectedWorkspaceIds = pendingProjectionWorkspaceIds
        pendingProjectionWorkspaceIds.removeAll(keepingCapacity: true)
        overview?.refreshCachedOverviewProjection(
            affectedWorkspaceIds: affectedWorkspaceIds,
            preservingViewport: mutation.sourceWorkspaceId == mutation.destinationWorkspaceId,
            update: update
        )
    }

    private func projectionWorkspaceIds(
        for mutation: StructuralMutation
    ) -> Set<WorkspaceDescriptor.ID> {
        var workspaceIds = mutation.affectedWorkspaceIds
        if let workspaceId = wmController?.workspaceManager.workspace(for: mutation.selectedHandle.id) {
            workspaceIds.insert(workspaceId)
        }
        return workspaceIds
    }

    private func activateStructuralDestination(_ mutation: StructuralMutation) -> Bool {
        guard let wmController,
              let monitor = wmController.workspaceManager.monitorForWorkspace(mutation.destinationWorkspaceId)
        else {
            return false
        }
        guard wmController.workspaceManager.setActiveWorkspace(
            mutation.destinationWorkspaceId,
            on: monitor.id
        ) else {
            return false
        }
        _ = wmController.workspaceManager.setInteractionMonitor(monitor.id)
        synchronizeStructuralSelection(mutation)
        projection.activeInteractionMonitorId = monitor.id
        projection.setSelectedWindowHandle(mutation.selectedHandle)
        return true
    }

    private func synchronizeStructuralSelection(_ mutation: StructuralMutation) {
        guard let wmController,
              wmController.workspaceManager.workspace(for: mutation.selectedHandle.id)
              == mutation.destinationWorkspaceId,
              let monitor = wmController.workspaceManager.monitorForWorkspace(mutation.destinationWorkspaceId)
        else {
            return
        }

        let nodeId = wmController.niriEngine?
            .findNode(for: mutation.selectedHandle, in: mutation.destinationWorkspaceId)?.id
        _ = wmController.workspaceManager.commitWorkspaceSelection(
            nodeId: nodeId,
            focusedToken: mutation.selectedHandle.id,
            in: mutation.destinationWorkspaceId,
            onMonitor: monitor.id
        )
    }
}
