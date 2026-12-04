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
        let settings = controller.settings
        engine.desktopTileMemory = settings.desktopTileMemory
        engine.onDesktopTileMemoryChange = { settings.desktopTileMemory = $0 }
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
            orientations[monitor.id] = FixedSettings.orientation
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
            // A strip whose screen is not resolved yet (first launch, a display event in progress) uses the engine's
            // fallback profile. It was External's defaults whatever the screen, so a window added in that moment
            // opened at External's opening width and the tile at External's narrowest width. The fallback is now the
            // tiled screen's own profile: the main display, the one the strip is put on.
            let monitors = controller.workspaceManager.monitors
            if let tiled = monitors.first(where: \.isMain) ?? monitors.first {
                let profile = controller.settings.profile(for: tiled)
                if engine.screenProfile != profile { engine.screenProfile = profile }
            }
            for monitor in controller.workspaceManager.monitors {
                let resolved = ResolvedNiriSettings.fixed(profile: controller.settings.profile(for: monitor))
                _ = engine.ensureMonitor(for: monitor.id, monitor: monitor, orientation: FixedSettings.orientation)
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

extension NiriLayoutHandler {
    /// Settles every column on a width its screen still offers, animating the ones that move.
    func snapColumnsToScreenWidths() {
        guard let controller else { return }
        for workspace in controller.workspaceManager.workspaces {
            var snapped = false
            withNiriWorkspaceContext(for: workspace.id) {
                engine, workspaceId, motion, state, _, workingFrame, gaps, orientation in
                let context = NiriInteractionContext(
                    workspaceId: workspaceId, motion: motion, workingFrame: workingFrame,
                    gaps: gaps, orientation: orientation
                )
                snapped = engine.snapColumnsToProfileWidths(context: context, state: &state)
                if snapped { startScrollAnimationIfNeeded(for: workspaceId, state: state, engine: engine) }
            }
            if snapped { requestLayoutCommandRelayout(in: workspace.id) }
        }
    }
}
