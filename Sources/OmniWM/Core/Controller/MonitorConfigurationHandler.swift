// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
struct MonitorConfigurationHandler {
    private weak var controller: WMController?
    private let inventory: NativeSpaceInventoryController
    private var displayObserver: DisplayConfigurationObserver?
    var currentMonitorsProvider: @MainActor () -> [Monitor] = { Monitor.current() }

    init(controller: WMController, inventory: NativeSpaceInventoryController) {
        self.controller = controller
        self.inventory = inventory
    }

    mutating func stopObserving() {
        displayObserver = nil
    }

    mutating func startObserving() {
        guard let controller else { return }
        let observer = DisplayConfigurationObserver(
            initialMonitors: controller.workspaceManager.monitors,
            monitorSampler: currentMonitorsProvider
        )
        observer.setEventHandler { event in
            EventIntake.post(.display(event))
        }
        displayObserver = observer
        observer.sampleNow()
    }

    func handle(_ event: DisplayConfigurationObserver.DisplayEvent) {
        let currentMonitors = currentMonitorsProvider()
        // Read the strip before anything below touches it; with no usable display nothing is saved or restored.
        let departure = Monitor.isUsableConfiguration(currentMonitors)
            ? controller?.niriLayoutHandler.screenDeparture()
            : nil
        if case let .disconnected(monitorId) = event,
           Monitor.isUsableConfiguration(currentMonitors),
           !currentMonitors.contains(where: { $0.id == monitorId })
        {
            handleMonitorDisconnect(monitorId: monitorId)
        }
        applyMonitorConfigurationChanged(currentMonitors: currentMonitors, departure: departure)
    }

    private func handleMonitorDisconnect(monitorId: Monitor.ID) {
        guard let controller else { return }
        controller.layoutRefreshController.cleanupForMonitorDisconnect(
            displayId: monitorId.displayId,
            migrateAnimations: false
        )

        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.cleanupRemovedMonitor(monitorId)
        }
    }

    @discardableResult
    func refreshForServiceStart(currentMonitors: [Monitor]) -> Bool {
        guard let controller else { return false }
        guard Monitor.isUsableConfiguration(currentMonitors) else { return false }
        guard controller.workspaceManager.monitors != currentMonitors else { return false }
        controller.workspaceManager.applyMonitorConfigurationChange(currentMonitors)
        return true
    }

    func applyMonitorConfigurationChanged(
        currentMonitors: [Monitor],
        departure: ScreenDeparture? = nil,
        performPostUpdateActions: Bool = true
    ) {
        guard let controller else { return }
        guard Monitor.isUsableConfiguration(currentMonitors) else {
            if performPostUpdateActions {
                inventory.schedule(reason: .monitorConfigurationChanged)
            }
            return
        }

        controller.workspaceManager.applyMonitorConfigurationChange(currentMonitors)
        guard performPostUpdateActions else { return }

        controller.syncMonitorsToNiriEngine()
        if let departure {
            controller.niriLayoutHandler.arriveOnScreen(after: departure)
        }
        controller.surfaceReconciler.noteWorldChanged()

        let focusedWsId = controller.workspaceManager.selectedManagedToken
            .flatMap { controller.workspaceManager.workspace(for: $0) }
        controller.workspaceManager.garbageCollectUnusedWorkspaces(focusedWorkspaceId: focusedWsId)

        inventory.schedule(reason: .monitorConfigurationChanged)
    }
}
