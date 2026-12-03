// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension NiriLayoutHandler {
    func enableNiriLayout(
        centerFocusedColumn: CenterFocusedColumn = .never,
        alwaysCenterSingleColumn: Bool = false
    ) {
        guard let controller else { return }
        let engine = NiriLayoutEngine()
        engine.centerFocusedColumn = centerFocusedColumn
        engine.alwaysCenterSingleColumn = alwaysCenterSingleColumn
        engine.renderStyle.tabIndicatorWidth = controller.tabRailStyle.reservedWidth
        engine.animationClock = controller.animationClock
        engine.edgePicturesAvailable = ScreenCapturePermissionMonitor.shared.isGranted
        controller.niriEngine = engine

        syncMonitorsToNiriEngine()

        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }

    func syncMonitorsToNiriEngine() {
        guard let controller, let engine = controller.niriEngine else { return }

        let currentMonitors = controller.workspaceManager.monitors
        var orientations: [Monitor.ID: Monitor.Orientation] = [:]
        orientations.reserveCapacity(currentMonitors.count)
        for monitor in currentMonitors {
            orientations[monitor.id] = controller.settings.monitors.effectiveOrientation(for: monitor)
        }
        let workspaceAssignments: [(workspaceId: WorkspaceDescriptor.ID, monitor: Monitor)] =
            controller.workspaceManager.workspaces.compactMap { workspace in
                guard let monitor = controller.workspaceManager.monitor(for: workspace.id) else { return nil }
                return (workspaceId: workspace.id, monitor: monitor)
            }
        controller.workspaceManager.withEngineMutationScope {
            engine.updateMonitors(currentMonitors, orientations: orientations)
        }
        refreshResolvedMonitorSettings()
        controller.workspaceManager.withEngineMutationScope {
            engine.syncWorkspaceAssignments(workspaceAssignments, orientations: orientations)
        }
    }

    func refreshResolvedMonitorSettings() {
        guard let controller, let engine = controller.niriEngine else { return }

        controller.workspaceManager.withEngineMutationScope {
            for monitor in controller.workspaceManager.monitors {
                var resolved = controller.settings.niri.resolved(for: monitor)
                resolved.screenProfile = controller.settings.screens.profile(for: monitor)
                _ = engine.ensureMonitor(
                    for: monitor.id,
                    monitor: monitor,
                    orientation: controller.settings.monitors.effectiveOrientation(for: monitor)
                )
                engine.updateMonitorSettings(resolved, for: monitor.id)
            }
        }
    }

    func updateNiriConfig(
        infiniteLoop: Bool? = nil,
        centerFocusedColumn: CenterFocusedColumn? = nil,
        alwaysCenterSingleColumn: Bool? = nil,
        singleWindowFit: SingleWindowFit? = nil,
        edgeOverscroll: NiriEdgeOverscroll? = nil,
        shrinkToFit: Bool? = nil,
        edgePeekShare: CGFloat?? = nil
    ) {
        guard let controller else { return }
        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.updateConfiguration(
                infiniteLoop: infiniteLoop,
                centerFocusedColumn: centerFocusedColumn,
                alwaysCenterSingleColumn: alwaysCenterSingleColumn,
                singleWindowFit: singleWindowFit,
                edgeOverscroll: edgeOverscroll,
                shrinkToFit: shrinkToFit,
                edgePeekShare: edgePeekShare
            )
        }
        refreshResolvedMonitorSettings()
        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }

    func updateNiriStripPolicies(_ policies: NiriStripPolicies) {
        guard let controller else { return }
        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.policies = policies
        }
        refreshResolvedMonitorSettings()
        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }
}
