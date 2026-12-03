// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension WorkspaceManager {

    func reconcileSnapshot() -> ReconcileSnapshot {
        var snapshot = reconcileReductionSnapshot()
        populateReconcileLayouts(&snapshot)
        return snapshot
    }

    func reconcileReductionSnapshot() -> ReconcileSnapshot {
        ReconcileSnapshot(
            topologyProfile: currentTopologyProfile(),
            focusSession: focusSessionSnapshot,
            windows: windowQueries.reconcileWindowSnapshots(),
            viewports: recordedViewportStates
        )
    }

    func populateReconcileLayouts(_ snapshot: inout ReconcileSnapshot) {
        var workspaceIds: Set<WorkspaceDescriptor.ID> = []
        do {
            let windows = snapshot.windows.span
            workspaceIds.reserveCapacity(min(windows.count, workspaceCatalog.count))
            for index in 0 ..< windows.count {
                workspaceIds.insert(windows[index].workspaceId)
            }
        }
        var layouts: [WorkspaceDescriptor.ID: LayoutTopology] = [:]
        for workspaceId in workspaceIds {
            let topology = layoutTopology(for: workspaceId)
            if topology.hasColumns {
                layouts[workspaceId] = topology
            }
        }
        snapshot.layouts = layouts
    }
}
