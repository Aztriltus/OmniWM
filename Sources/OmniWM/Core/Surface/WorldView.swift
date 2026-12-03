// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

@MainActor
struct WorldView {
    private let controller: WMController
    private let liveBoundsProvider: ((Int) -> CGRect?)?

    init(
        controller: WMController,
        liveBoundsProvider: ((Int) -> CGRect?)? = nil
    ) {
        self.controller = controller
        self.liveBoundsProvider = liveBoundsProvider
    }

    var hasStartedServices: Bool {
        controller.hasStartedServices
    }

    var monitors: [Monitor] {
        controller.workspaceManager.monitors
    }

    var renderableFocusToken: WindowToken? {
        controller.workspaceManager.renderableFocusToken
    }

    var borderFocusToken: WindowToken? {
        controller.workspaceManager.borderFocusToken
    }

    var suppressedFocusToken: WindowToken? {
        controller.workspaceManager.suppressedFocusToken
    }

    var systemModalFocusToken: WindowToken? {
        controller.workspaceManager.systemModalFocusToken
    }

    func hasPendingNativeFullscreenTransition(for token: WindowToken) -> Bool {
        controller.workspaceManager.hasPendingNativeFullscreenTransition(for: token)
    }

    func hasPendingNativeFullscreenTransition(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        controller.workspaceManager.hasPendingNativeFullscreenTransition(in: workspaceId)
    }

    var spaceTopology: SpaceTopology {
        _read { yield controller.workspaceManager.spaceTopology }
    }

    var borderConfig: BorderConfig {
        controller.resolvedBorderConfig()
    }

    func entry(for token: WindowToken) -> WindowState? {
        controller.workspaceManager.entry(for: token)
    }

    func isWindowFullscreenInLayout(_ token: WindowToken) -> Bool {
        entry(for: token).map { isWindowFullscreenInLayout($0) } ?? false
    }

    func isWindowFullscreenInLayout(_ entry: borrowing WindowState) -> Bool {
        switch controller.workspaceManager.activeLayoutKind(for: entry.workspaceId) {
        case .dwindle:
            return controller.dwindleEngine?.isWindowFullscreen(entry.token, in: entry.workspaceId) == true
        case .niri:
            return controller.niriEngine?.isWindowFullscreen(entry.token, in: entry.workspaceId) == true
        }
    }

    func isManagedWindowDisplayable(_ entry: borrowing WindowState) -> Bool {
        controller.isManagedWindowDisplayable(entry)
    }

    @MainActor
    struct BorderLifecycle {
        fileprivate let handler: AXEventHandler

        func hasPendingClose(for entry: borrowing WindowState) -> Bool {
            handler.hasPendingWindowClose(entry.token, workspaceId: entry.workspaceId)
        }

        func isSuppressedByOrderOut(for entry: borrowing WindowState) -> Bool {
            handler.isBorderSuppressedByOrderOut(for: entry.token, admission: entry.admission)
        }
    }

    var borderLifecycle: BorderLifecycle {
        BorderLifecycle(handler: controller.axEventHandler)
    }

    func isWorkspaceVisible(_ workspaceId: WorkspaceDescriptor.ID) -> Bool {
        controller.workspaceManager.visibleWorkspaceIds().contains(workspaceId)
    }

    func tabRailInfos() -> [TabRailInfo] {
        var infos = controller.niriLayoutHandler.desiredTabRailInfos()
        infos.append(contentsOf: controller.dwindleLayoutHandler.desiredTabRailInfos())
        return infos
    }

    var tabRailStyle: TabRailStyle {
        controller.tabRailStyle
    }

    var observesScriptLayout: Bool {
        controller.scriptLayoutObserver != nil
    }

    func niriColumnSummaries(
        usesLiveBackingScale: Bool = false
    ) -> [WorkspaceDescriptor.ID: NiriColumnSummary] {
        var summaries: [WorkspaceDescriptor.ID: NiriColumnSummary] = [:]
        for workspace in controller.workspaceManager.workspaces {
            summaries[workspace.id] = controller.niriLayoutHandler.columnSummary(
                for: workspace.id, usesLiveBackingScale: usesLiveBackingScale
            )
        }
        return summaries
    }

    func parkingEdgeMasks() -> [DesiredParkingEdgeMask] {
        guard !controller.settings.focus.parkingEdgeMasksEnabledUntracked else { return navigableParkingEdgeMasks() }
        guard controller.settings.focus.edgeNavigationEnabledUntracked else { return [] }
        var masks = navigableParkingEdgeMasks()
        var kept = 0
        for index in masks.indices where masks[index].navigation != nil {
            masks.swapAt(kept, index)
            masks[kept].drawsMask = false
            kept += 1
        }
        masks.removeSubrange(kept...)
        return masks
    }

    private func navigableParkingEdgeMasks() -> [DesiredParkingEdgeMask] {
        var masks = SurfaceDerivation.deriveParkingEdgeMasks(monitors: monitors, spaceTopology: spaceTopology)
        guard controller.isEnabled, !controller.isOverviewOpen(),
              !controller.mouseEventHandler.isInputSuppressed,
              let engine = controller.niriEngine
        else { return masks }

        let navigationEnabled = controller.settings.focus.edgeNavigationEnabledUntracked
        for monitor in monitors {
            guard masks.contains(where: { $0.key.monitorId == monitor.id }),
                  let workspace = controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id),
                  controller.workspaceManager.activeLayoutKind(for: workspace.id) == .niri,
                  !hasPendingNativeFullscreenTransition(in: workspace.id)
            else { continue }
            if !navigationEnabled {
                guard engine.hasProjectedColumns(in: workspace.id),
                      controller.settings.monitors.effectiveOrientation(for: monitor) == .vertical
                else { continue }
                Self.setParkingEdgeMask(.bottom, on: monitor, navigation: nil, masks: &masks)
                Self.setParkingEdgeMask(.top, on: monitor, navigation: nil, masks: &masks)
                continue
            }
            let columns = engine.projectedColumns(in: workspace.id)
            guard !columns.isEmpty else { continue }
            let state = controller.workspaceManager.niriViewportState(for: workspace.id)
            let activeIndex = engine.projectedActiveColumnIndex(state: state, columns: columns, in: workspace.id)
            let orientation = controller.settings.monitors.effectiveOrientation(for: monitor)
            let sides: [ParkingEdgeMaskKey.Side] = orientation == .horizontal ? [.left, .right] : [.bottom, .top]
            for side in sides {
                let targetIndex = activeIndex + side.step
                let navigation: ParkingEdgeNavigation? = if columns.indices.contains(targetIndex),
                                                            let window = engine
                                                                .projectedActiveWindow(in: columns[targetIndex])
                {
                    ParkingEdgeNavigation(
                        workspaceId: workspace.id,
                        target: window.token,
                        hoverEnabled: controller.focusFollowsMouseEnabled
                    )
                } else {
                    nil
                }
                Self.setParkingEdgeMask(side, on: monitor, navigation: navigation, masks: &masks)
            }
        }
        return masks
    }

    private static func setParkingEdgeMask(
        _ side: ParkingEdgeMaskKey.Side,
        on monitor: borrowing Monitor,
        navigation: ParkingEdgeNavigation?,
        masks: inout [DesiredParkingEdgeMask]
    ) {
        let key = ParkingEdgeMaskKey(monitorId: monitor.id, side: side)
        if let index = masks.firstIndex(where: { $0.key == key }) {
            masks[index].navigation = navigation
        } else {
            let frame = side.frame(in: monitor.visibleFrame)
            masks.append(DesiredParkingEdgeMask(key: key, frame: frame, navigation: navigation))
        }
    }

    func nativeFullscreenPlaceholders() -> [NativeFullscreenPlaceholderUpdate] {
        let workspaceManager = controller.workspaceManager
        var updates: [NativeFullscreenPlaceholderUpdate] = []
        for record in workspaceManager.nativeFullscreenRecordsByOriginalToken.values {
            let entry = workspaceManager.entry(for: record.currentToken)
            updates.append(
                NativeFullscreenPlaceholderUpdate(
                    originalToken: record.originalToken,
                    currentToken: record.currentToken,
                    workspaceId: record.workspaceId,
                    windowTitle: entry?.managedReplacementMetadata?.title ?? "",
                    frame: .zero,
                    displayContext: nil,
                    selected: workspaceManager.selectedManagedToken == record.currentToken
                        || workspaceManager.pendingFocusedToken == record.currentToken,
                    visible: record.transition == .suspended
                        && entry?.layoutReason == .nativeFullscreen
                        && entry.map(isPlaceholderDescriptorVisible(entry:)) == true
                )
            )
        }
        updates.sort {
            ($0.originalToken.pid, $0.originalToken.windowId) < ($1.originalToken.pid, $1.originalToken.windowId)
        }
        return updates
    }

    private func isPlaceholderDescriptorVisible(entry: WindowState) -> Bool {
        let workspaceManager = controller.workspaceManager
        guard isWorkspaceVisible(entry.workspaceId),
              !workspaceManager.isWindowSuppressedByMacOS(entry.token),
              !workspaceManager.isHiddenInCorner(entry.token)
        else { return false }
        guard spaceTopology.isPopulated,
              let monitor = workspaceManager.monitor(for: entry.workspaceId),
              spaceTopology.isDisplayShowingFullscreenSpace(on: monitor) == false
        else { return false }
        return true
    }

    func borderFrame(for entry: WindowState) -> CGRect? {
        if let observed = observedWindowBounds(windowId: entry.windowId) {
            return observed
        }
        BorderOpMetricsRecorder.shared.noteBoundsQueryFallback()
        if let pending = controller.axManager.pendingFrameWrite(for: entry.windowId) {
            return pending
        }
        return cachedBorderFrame(for: entry)
    }

    func hasMotion(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        controller.workspaceManager.animationDriver.hasMotion(in: workspaceId)
    }

    func cachedBorderFrame(for entry: WindowState) -> CGRect? {
        if let pending = controller.axManager.pendingFrameWrite(for: entry.windowId) {
            return pending
        }
        if entry.mode == .floating {
            if let observed = entry.observedState.frame {
                return observed
            }
            if let desired = entry.desiredState.floatingFrame {
                return desired
            }
            if let lastFloatingFrame = entry.floatingState?.lastFrame {
                return lastFloatingFrame
            }
        } else if let applied = controller.axManager.lastAppliedFrame(for: entry.windowId) {
            return applied
        }
        return nil
    }

    func observedWindowBounds(windowId: Int) -> CGRect? {
        if let liveBoundsProvider {
            return liveBoundsProvider(windowId)
        }
        guard windowId > 0,
              let bounds = MainThreadAXSpanTrace.measure(.borderLiveBounds, windowId: windowId, {
                  SkyLight.shared.getWindowBounds(UInt32(windowId))
              }, succeeded: { $0 != nil }),
              bounds.width > 0, bounds.height > 0
        else {
            return nil
        }
        return ScreenCoordinateSpace.toAppKit(rect: bounds)
    }
}

extension WorldView {
    func edgePicturePresentation(for entry: borrowing WindowState) -> NiriEdgePicturePresentation? {
        guard entry.layoutReason == .standard,
              !controller.workspaceManager.isWindowSuppressedByMacOS(entry)
        else { return nil }
        if let hidden = entry.hiddenState, hidden.offscreenSide == nil { return nil }
        return controller.niriEdgePictures.presentation(for: entry.token)
    }
}
