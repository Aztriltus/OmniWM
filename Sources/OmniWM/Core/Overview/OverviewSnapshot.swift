// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewSnapshot {
    private weak var wmController: WMController?
    private let facts: OverviewWindowFacts
    private(set) var workspaces: [OverviewWorkspaceLayoutItem] = []
    private(set) var windows: [WindowHandle: OverviewWindowLayoutData] = [:]
    private(set) var niriSnapshotsByWorkspace: [WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot] = [:]

    init(wmController: WMController, facts: OverviewWindowFacts) {
        self.wmController = wmController
        self.facts = facts
    }

    var windowIds: [Int] {
        windows.values.map(\.token.windowId).sorted()
    }

    func reset() {
        workspaces = []
        windows = [:]
        niriSnapshotsByWorkspace = [:]
    }

    func remove(_ handle: WindowHandle) -> OverviewWindowLayoutData? {
        windows.removeValue(forKey: handle)
    }

    func refresh(affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>, settledNiriFrames: Bool = false) {
        guard let wmController else { return }
        let workspaceManager = wmController.workspaceManager
        refreshWorkspaces(workspaceManager: workspaceManager)
        let projections = refreshEngineProjections(
            affectedWorkspaceIds: affectedWorkspaceIds,
            wmController: wmController,
            settledNiriFrames: settledNiriFrames
        )
        refreshCachedWindows(engineFrames: projections.frames)
        for workspaceId in projections.niriWorkspaceIds {
            reconcileNiriOverviewProjection(
                workspaceId: workspaceId,
                frames: projections.frames
            )
        }
    }

    private func refreshWorkspaces(workspaceManager: WorkspaceManager) {
        guard let wmController else { return }
        var workspaces: [OverviewWorkspaceLayoutItem] = []
        for monitor in workspaceManager.monitors {
            let activeWorkspaceId = workspaceManager.activeWorkspace(on: monitor.id)?.id
            for workspace in displayedWorkspaces(
                on: monitor,
                activeWorkspaceId: activeWorkspaceId,
                workspaceManager: workspaceManager
            ) {
                workspaces.append(OverviewWorkspaceLayoutItem(
                    id: workspace.id,
                    name: wmController.settings.workspaces.displayName(for: workspace.name),
                    isActive: workspace.id == activeWorkspaceId,
                    displayId: monitor.displayId
                ))
            }
        }
        self.workspaces = workspaces
    }

    private struct EngineProjections {
        var frames: [WindowToken: CGRect]
        var niriWorkspaceIds: Set<WorkspaceDescriptor.ID>
    }

    private func refreshEngineProjections(
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>,
        wmController: WMController,
        settledNiriFrames: Bool
    ) -> EngineProjections {
        var engineFrames: [WindowToken: CGRect] = [:]
        var niriWorkspaceIds: Set<WorkspaceDescriptor.ID> = []
        for workspaceId in affectedWorkspaceIds {
            niriWorkspaceIds.insert(workspaceId)
            let frames = (settledNiriFrames ? wmController.niriLayoutHandler.settledFrames(in: workspaceId) : nil)
                ?? wmController.niriEngine?.captureWindowFrames(in: workspaceId)
            if let frames {
                engineFrames.merge(frames) { _, new in new }
            }
            if let snapshot = wmController.niriLayoutHandler.overviewSnapshot(for: workspaceId),
               let filteredSnapshot = facts.cachedNiriSnapshot(snapshot)
            {
                niriSnapshotsByWorkspace[workspaceId] = filteredSnapshot
            } else {
                niriSnapshotsByWorkspace.removeValue(forKey: workspaceId)
            }
        }

        return EngineProjections(frames: engineFrames, niriWorkspaceIds: niriWorkspaceIds)
    }

    private func refreshCachedWindows(engineFrames: [WindowToken: CGRect]) {
        var staleHandles: [WindowHandle] = []
        for (handle, data) in windows {
            guard let entry = facts.visibleManagedEntry(for: handle) else {
                staleHandles.append(handle)
                continue
            }
            let frame = engineFrames[entry.token] ?? data.frame
            let title = facts.presentationTitle(for: entry, fallback: data.title)
            if entry.token != data.token || entry.workspaceId != data.workspaceId || frame != data.frame || data
                .floatingPreviewFrame != facts.floatingPreviewFrame(for: entry)
                || data.title != title
            {
                windows[handle] = OverviewWindowLayoutData(
                    token: entry.token,
                    workspaceId: entry.workspaceId,
                    title: title,
                    appName: data.appName,
                    appIcon: data.appIcon,
                    frame: frame,
                    isNativeFullscreen: data.isNativeFullscreen,
                    floatingPreviewFrame: facts.floatingPreviewFrame(for: entry)
                )
            }
        }
        for handle in staleHandles {
            windows.removeValue(forKey: handle)
        }
    }

    func build() {
        guard let wmController else { return }
        let workspaceManager = wmController.workspaceManager

        var workspaces: [OverviewWorkspaceLayoutItem] = []
        var windowData: [WindowHandle: OverviewWindowLayoutData] = [:]

        for monitor in workspaceManager.monitors {
            let activeWs = workspaceManager.activeWorkspace(on: monitor.id)

            for ws in displayedWorkspaces(
                on: monitor,
                activeWorkspaceId: activeWs?.id,
                workspaceManager: workspaceManager
            ) {
                workspaces.append(OverviewWorkspaceLayoutItem(
                    id: ws.id,
                    name: wmController.settings.workspaces.displayName(for: ws.name),
                    isActive: ws.id == activeWs?.id,
                    displayId: monitor.displayId
                ))

                for entry in workspaceManager.entries(in: ws.id) {
                    guard facts.isOverviewEligible(entry, workspaceManager: workspaceManager),
                          let handle = workspaceManager.handle(for: entry.token)
                    else {
                        continue
                    }

                    windowData[handle] = facts.makeOverviewWindowData(
                        for: entry,
                        preferredFrame: nil,
                        appInfoCache: wmController.appInfoCache
                    )
                }
            }
        }

        self.workspaces = workspaces
        windows = windowData
        niriSnapshotsByWorkspace = buildNiriOverviewSnapshots()
    }

    private func displayedWorkspaces(
        on monitor: Monitor,
        activeWorkspaceId: WorkspaceDescriptor.ID?,
        workspaceManager: WorkspaceManager
    ) -> [WorkspaceDescriptor] {
        _ = activeWorkspaceId
        return workspaceManager.workspaces(on: monitor.id)
    }
}

extension OverviewSnapshot {
    private func reconcileNiriOverviewProjection(
        workspaceId: WorkspaceDescriptor.ID,
        frames: [WindowToken: CGRect]
    ) {
        guard let wmController else { return }
        let workspaceManager = wmController.workspaceManager
        var desiredHandles: Set<WindowHandle> = []

        for entry in workspaceManager.entries(in: workspaceId) {
            guard facts.isOverviewEligible(entry, workspaceManager: workspaceManager),
                  let handle = workspaceManager.handle(for: entry.token)
            else {
                continue
            }

            desiredHandles.insert(handle)
            let frame = frames[entry.token]
                ?? windows[handle]?.frame
                ?? facts.windowFrame(entry)
                ?? .zero
            if let data = windows[handle] {
                if data.token != entry.token || data.workspaceId != workspaceId || data.frame != frame || data
                    .floatingPreviewFrame != facts.floatingPreviewFrame(for: entry)
                {
                    windows[handle] = OverviewWindowLayoutData(
                        token: entry.token,
                        workspaceId: workspaceId,
                        title: data.title,
                        appName: data.appName,
                        appIcon: data.appIcon,
                        frame: frame,
                        isNativeFullscreen: data.isNativeFullscreen,
                        floatingPreviewFrame: facts.floatingPreviewFrame(for: entry)
                    )
                }
            } else {
                windows[handle] = facts.makeOverviewWindowData(
                    for: entry,
                    preferredFrame: frame,
                    appInfoCache: wmController.appInfoCache
                )
            }
        }

        let staleHandles = windows.compactMap { handle, data in
            data.workspaceId == workspaceId && !desiredHandles.contains(handle) ? handle : nil
        }
        for handle in staleHandles {
            windows.removeValue(forKey: handle)
        }
    }

    private func buildNiriOverviewSnapshots() -> [WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot] {
        guard let wmController, wmController.niriEngine != nil else { return [:] }

        var snapshots: [WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot] = [:]
        snapshots.reserveCapacity(workspaces.count)

        for workspace in workspaces {
            guard let snapshot = wmController.niriLayoutHandler.overviewSnapshot(for: workspace.id),
                  let filteredSnapshot = facts.cachedNiriSnapshot(snapshot)
            else {
                continue
            }
            snapshots[workspace.id] = filteredSnapshot
        }

        return snapshots
    }
}
