// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension WorkspaceManager {
    func monitorForWorkspace(_ workspaceId: WorkspaceDescriptor.ID) -> Monitor? {
        guard let monitorId = resolvedWorkspaceMonitorId(for: workspaceId) else { return nil }
        return monitor(byId: monitorId)
    }

    func monitor(for workspaceId: WorkspaceDescriptor.ID) -> Monitor? {
        monitorForWorkspace(workspaceId)
    }

    func monitorId(for workspaceId: WorkspaceDescriptor.ID) -> Monitor.ID? {
        monitorForWorkspace(workspaceId)?.id
    }

    func runtimeOverrideReconnectAssignments(
        previousMonitors: [Monitor],
        newMonitors: [Monitor]
    ) -> [Monitor.ID: WorkspaceDescriptor.ID] {
        let previous = Monitor.sortedByPosition(previousMonitors)
        let next = Monitor.sortedByPosition(newMonitors)
        let visibleWorkspaceIds = visibleWorkspaceIds()
        var candidatesByMonitor: [Monitor.ID: [WorkspaceDescriptor.ID]] = [:]

        for workspace in sortedWorkspaces() {
            guard let runtimeOverride = workspace.runtimeMonitorOverride,
                  runtimeOverride.resolveMonitor(in: previous) == nil,
                  let targetMonitor = runtimeOverride.resolveMonitor(in: next)
            else {
                continue
            }
            candidatesByMonitor[targetMonitor.id, default: []].append(workspace.id)
        }

        var assignments: [Monitor.ID: WorkspaceDescriptor.ID] = [:]
        for (monitorId, candidates) in candidatesByMonitor {
            guard let visibleWorkspaceId = candidates.first(where: visibleWorkspaceIds.contains) else {
                continue
            }
            assignments[monitorId] = visibleWorkspaceId
        }
        return assignments
    }

    func translatedFloatingStates(
        in workspaceId: WorkspaceDescriptor.ID,
        to targetMonitor: Monitor
    ) -> [WindowToken: FloatingState] {
        let entries = entries(in: workspaceId)
        var states: [WindowToken: FloatingState] = [:]
        states.reserveCapacity(entries.count)

        for entry in entries {
            guard entry.mode == .floating,
                  entry.layoutReason == .standard,
                  !isScratchpadToken(entry.token),
                  let existingState = entry.floatingState,
                  let frame = resolvedFloatingFrame(for: entry.token, preferredMonitor: targetMonitor)
            else {
                continue
            }
            states[entry.token] = FloatingState(
                lastFrame: frame,
                normalizedOrigin: existingState.normalizedOrigin,
                referenceMonitorId: targetMonitor.id,
                restoreToFloating: existingState.restoreToFloating
            )
        }
        return states
    }
}
