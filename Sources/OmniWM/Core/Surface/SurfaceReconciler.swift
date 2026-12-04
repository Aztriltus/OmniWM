// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import Foundation

@MainActor
final class SurfaceReconciler {
    typealias TabRailApply = @MainActor (WMController, [TabRailInfo], Bool) -> Void
    typealias NativeFullscreenPlaceholderApply = @MainActor (
        WMController,
        [NativeFullscreenPlaceholderUpdate],
        Bool
    ) -> Void

    weak var controller: WMController?
    private(set) var reconcileScheduled = false
    private(set) var forceOrderingOnNextReconcile = false
    private let parkingEdgeMaskManager = ParkingEdgeMaskManager()
    private let desktopTileFrameManager = DesktopTileFrameManager()
    private let applyTabRails: TabRailApply
    private let applyNativeFullscreenPlaceholders: NativeFullscreenPlaceholderApply
    let nativeFullscreenState = NativeFullscreenSurfaceState()
    private(set) var appliedScene = DesiredSurfaceScene.empty

    func nativeFullscreenDiagnosticsSnapshot() -> FullscreenSurfaceDiagnosticsSnapshot {
        nativeFullscreenState.diagnostics(applied: appliedScene.placeholders, controller: controller)
    }

    init(
        controller: WMController,
        applyTabRails: @escaping TabRailApply = { controller, infos, forceOrdering in
            controller.tabRailManager.updateRails(
                infos, forceOrdering: forceOrdering, style: controller.tabRailStyle
            )
        },
        applyNativeFullscreenPlaceholders: @escaping NativeFullscreenPlaceholderApply = {
            controller,
            placeholders,
            forceOrdering in
            controller.nativeFullscreenPlaceholderManager.apply(
                placeholders,
                forceOrdering: forceOrdering
            )
        }
    ) {
        self.controller = controller
        self.applyTabRails = applyTabRails
        self.applyNativeFullscreenPlaceholders = applyNativeFullscreenPlaceholders
        configureParkingEdgeCallbacks(parkingEdgeMaskManager)
        desktopTileFrameManager.onTileClicked = { [weak self] monitorId in
            guard let controller = self?.controller, controller.isEnabled, !controller.isOverviewOpen(),
                  !controller.mouseEventHandler.isInputSuppressed
            else { return }
            controller.niriLayoutHandler.selectDesktopTile(onMonitor: monitorId)
        }
        desktopTileFrameManager.onEdgeDrag = { [weak self] monitorId, drag in
            guard let controller = self?.controller else { return }
            if case .began = drag {
                guard controller.isEnabled, !controller.isTilingPaused, !controller.isOverviewOpen(),
                      !controller.mouseEventHandler.isInputSuppressed
                else { return }
            }
            controller.niriLayoutHandler.handleDesktopTileEdgeDrag(drag, onMonitor: monitorId)
        }
    }

    func noteRestackOccurred() {
        forceOrderingOnNextReconcile = true
        noteWorldChanged()
    }

    func reconcileNow() {
        let forceOrdering = forceOrderingOnNextReconcile
        reconcileScheduled = false
        forceOrderingOnNextReconcile = false
        OverviewMainThreadProfiler.shared.measure(.surfaces) { runFullReconcile(forceOrdering: forceOrdering) }
    }

    func applyAcceptedNativeFullscreenSlots(
        _ slots: [WindowToken: NativeFullscreenSlotProjection],
        workspaceId: WorkspaceDescriptor.ID,
        displayId: CGDirectDisplayID,
        displayContext: NativeFullscreenDisplayContext
    ) {
        guard let controller else { return }
        let update = NativeFullscreenSurfaceProjectionUpdate(
            slots: slots,
            workspaceId: workspaceId,
            displayId: displayId,
            displayContext: displayContext
        )
        guard nativeFullscreenState.accept(update, controller: controller) else { return }

        var needsManagerApply = false
        for index in appliedScene.placeholders.indices {
            let previous = appliedScene.placeholders[index]
            guard previous.workspaceId == workspaceId,
                  let descriptor = nativeFullscreenState.descriptor(for: previous.originalToken)
            else { continue }

            let resolution = nativeFullscreenState.resolvedNativeFullscreenPlaceholder(
                descriptor,
                previous: previous,
                controller: controller
            )
            let next = resolution.update
            guard next != previous else { continue }

            appliedScene.placeholders[index] = next
            NativeFullscreenSurfaceTrace.traceSurfaceAppliedIfSignificant(
                next,
                previous: previous,
                reason: resolution.reason
            )
            if previous.originalToken == next.originalToken,
               previous.currentToken == next.currentToken,
               previous.workspaceId == next.workspaceId,
               previous.selected == next.selected,
               previous.visible == next.visible
            {
                controller.nativeFullscreenPlaceholderManager.moveForAnimation(next)
            } else {
                needsManagerApply = true
            }
        }

        if needsManagerApply {
            controller.nativeFullscreenPlaceholderManager.apply(appliedScene.placeholders)
        }
    }

    func applyAcceptedTabRailGeometry(
        _ commands: [TabRailGeometryCommand],
        workspaceId: WorkspaceDescriptor.ID,
        displayId: CGDirectDisplayID
    ) {
        guard !commands.isEmpty,
              let controller,
              controller.hasStartedServices,
              let monitor = controller.workspaceManager.monitor(for: workspaceId),
              monitor.displayId == displayId,
              controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id)?.id == workspaceId
        else {
            return
        }
        controller.tabRailManager.applyAnimationGeometry(commands, in: workspaceId)
    }

    /// The desktop tile's frame as a layout tick placed it, moved in the same tick as the windows.
    func applyAcceptedDesktopTileFrame(
        _ frame: DesiredDesktopTileFrame?,
        workspaceId: WorkspaceDescriptor.ID,
        displayId: CGDirectDisplayID
    ) {
        guard let frame,
              let controller,
              controller.hasStartedServices,
              frame.monitorId.displayId == displayId,
              let monitor = controller.workspaceManager.monitor(for: workspaceId),
              monitor.displayId == displayId,
              controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id)?.id == workspaceId
        else { return }
        if let index = appliedScene.desktopTileFrames.firstIndex(where: { $0.monitorId == frame.monitorId }) {
            guard appliedScene.desktopTileFrames[index] != frame else { return }
            appliedScene.desktopTileFrames[index] = frame
        } else {
            appliedScene.desktopTileFrames.append(frame)
        }
        desktopTileFrameManager.apply(appliedScene.desktopTileFrames)
    }

    func cleanup() {
        reconcileScheduled = false
        forceOrderingOnNextReconcile = false
        parkingEdgeMaskManager.removeAll()
        desktopTileFrameManager.removeAll()
        nativeFullscreenState.cleanup()
        appliedScene = .empty
    }

    private func flushScheduledReconcile() {
        guard reconcileScheduled else { return }
        reconcileNow()
    }

    private func runFullReconcile(forceOrdering: Bool) {
        guard let controller else { return }
        let world = WorldView(controller: controller)
        nativeFullscreenState.prepareForReconcile(
            servicesStarted: world.hasStartedServices,
            workspaceManager: controller.workspaceManager
        )
        var desired = SurfaceDerivation.derive(world: world)
        nativeFullscreenState.replaceDescriptors(desired.placeholders)
        desired.placeholders = desired.placeholders.map { descriptor in
            let previous = appliedScene.placeholders.first {
                $0.originalToken == descriptor.originalToken
            }
            let resolution = nativeFullscreenState.resolvedNativeFullscreenPlaceholder(
                descriptor,
                previous: previous,
                controller: controller
            )
            let resolved = resolution.update
            if resolved != previous {
                NativeFullscreenSurfaceTrace.traceSurfaceAppliedIfSignificant(
                    resolved,
                    previous: previous,
                    reason: resolution.reason
                )
            }
            return resolved
        }
        applyFull(desired, on: controller, forceOrdering: forceOrdering)
    }

    private func applyFull(_ desired: DesiredSurfaceScene, on controller: WMController, forceOrdering: Bool) {
        if desired.tabRails != appliedScene.tabRails || desired.tabRailStyle != appliedScene
            .tabRailStyle || forceOrdering
        {
            applyTabRails(controller, desired.tabRails, forceOrdering)
        }
        if desired.placeholders != appliedScene.placeholders || forceOrdering {
            applyNativeFullscreenPlaceholders(controller, desired.placeholders, forceOrdering)
        }
        parkingEdgeMaskManager.apply(desired.parkingEdgeMasks)
        if desired.desktopTileFrames != appliedScene.desktopTileFrames {
            desktopTileFrameManager.apply(desired.desktopTileFrames)
        }
        appliedScene = desired
    }
}

extension SurfaceReconciler {
    func noteWorldChanged() {
        guard !reconcileScheduled else { return }
        reconcileScheduled = true
        let mainRunLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(mainRunLoop, CFRunLoopMode.commonModes.rawValue) {
            MainActor.assumeIsolated {
                self.flushScheduledReconcile()
            }
        }
        CFRunLoopWakeUp(mainRunLoop)
    }

    func noteInvalidation(_ scope: SessionSurfaceInvalidationScope) {
        switch scope {
        case .full:
            noteWorldChanged()
        case .layoutEdge:
            if !appliedScene.tabRails.isEmpty { noteWorldChanged() }
        }
    }

    func reapplyParkingEdgeMasks() {
        parkingEdgeMaskManager.apply(appliedScene.parkingEdgeMasks)
    }
}
