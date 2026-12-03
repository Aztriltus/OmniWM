// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    var hasLatestFocusFollowsMouseSample: Bool {
        state.latestFocusFollowsMouseSample != nil
    }

    /// Focus does not follow the mouse: a plain move only ends interactions that no longer apply.
    func handleMouseMovedFromTap(
        at _: CGPoint,
        modifiersRawValue _: UInt64,
        windowIdUnderPointer _: Int?
    ) {
        guard let controller else { return }
        guard controller.isEnabled, !controller.isOverviewOpen() else {
            cancelActiveMouseInteraction()
            return
        }
        guard !state.isResizing else { return }
        resetHoveredEdgesIfNeeded()
    }

    func workspaceIdForPointer(at location: CGPoint) -> WorkspaceDescriptor.ID? {
        guard let controller else { return nil }
        guard let monitor = location.monitorApproximation(in: controller.workspaceManager.monitors) else {
            return controller.activeWorkspace()?.id
        }
        return controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id)?.id
    }

    func resolvedNiriOrientation(
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor
    ) -> Monitor.Orientation {
        FixedSettings.orientation
    }

    func shouldBlockOwnWindowInput(
        at location: CGPoint, windowIdUnderPointer: Int? = nil, excludingWindow: NSWindow? = nil
    ) -> Bool {
        guard let controller, controller.isPointInOwnWindow(location, excludingWindow: excludingWindow)
        else { return false }
        if let windowIdUnderPointer, windowIdUnderPointer > 0,
           excludingWindow != nil || !controller.isOwnedWindow(windowNumber: windowIdUnderPointer)
        {
            return controller.ownedWindowRegistry.contains(
                point: location, excluding: [.niriEdgePicture], excludingWindow: excludingWindow
            )
        }
        return true
    }

    func shouldBlockOwnWindowGestureInput(at location: CGPoint) -> Bool {
        controller?.ownedWindowRegistry.contains(point: location, excluding: SurfaceKind.gestureTransparent) == true
    }

    func hasPendingNativeFullscreenTransition(at location: CGPoint) -> Bool {
        guard let workspaceManager = controller?.workspaceManager else { return false }
        guard let monitor = location.monitorApproximation(in: workspaceManager.monitors),
              let workspace = workspaceManager.activeWorkspaceOrFirst(on: monitor.id)
        else {
            return workspaceManager.hasPendingNativeFullscreenTransition
        }
        return workspaceManager.hasPendingNativeFullscreenTransition(in: workspace.id)
    }

    func isPointerDisplayShowingFullscreenSpace(at location: CGPoint) -> Bool {
        guard let controller else { return false }
        let workspaceManager = controller.workspaceManager
        guard workspaceManager.hasNativeFullscreenLifecycleContext else { return false }
        let topology = workspaceManager.spaceTopology
        guard topology.isPopulated,
              let monitor = location.monitorApproximation(in: workspaceManager.monitors)
        else { return true }
        return topology.isDisplayShowingFullscreenSpace(on: monitor) ?? true
    }
}
