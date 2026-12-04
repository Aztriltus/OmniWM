// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewViewportProjection {
    private weak var wmController: WMController?
    private let overviewSnapshot: OverviewSnapshot
    private(set) var layoutsByMonitor: [Monitor.ID: OverviewLayout] = [:]
    /// While a window is dragged: where every window would be if it were dropped now. Hit-testing keeps using
    /// `layoutsByMonitor`, so the target never chases the windows it moves.
    var dragArrangement: OverviewDragArrangement?
    var searchQuery = ""
    var scale: CGFloat = 1.0
    var selection: OverviewSelection?
    var selectedWindowHandle: WindowHandle? {
        get { selection?.windowHandle }
        set { selection = newValue.map(OverviewSelection.window) }
    }

    var activeInteractionMonitorId: Monitor.ID?
    static let zoomEpsilon: CGFloat = 0.0001

    init(wmController: WMController, snapshot: OverviewSnapshot, scale: CGFloat) {
        self.wmController = wmController
        overviewSnapshot = snapshot
        self.scale = scale
    }

    func resetLayouts() {
        layoutsByMonitor = [:]
        dragArrangement = nil
    }

    /// The layout drawn on `monitorId`: the projected one, with the outcome of the current drag applied.
    func displayedLayout(for monitorId: Monitor.ID) -> OverviewLayout? {
        guard let layout = layoutsByMonitor[monitorId] else { return nil }
        guard let dragArrangement, dragArrangement.monitorId == monitorId else { return layout }
        return layout.applying(dragArrangement)
    }

    /// Overview frames, in this monitor's layout, for the strip as `outcome` describes it: fitted by the same rule as
    /// the strip itself, so the others part (and lines re-wrap) to make room exactly as the committed drop will.
    func outcomeFrames(
        on monitorId: Monitor.ID,
        workspaceId: WorkspaceDescriptor.ID,
        outcome: NiriOverviewWorkspaceSnapshot
    ) -> [WindowHandle: CGRect]? {
        guard let wmController,
              let monitor = wmController.workspaceManager.monitor(byId: monitorId),
              layoutsByMonitor[monitorId] != nil
        else { return nil }
        var snapshots = overviewSnapshot.niriSnapshotsByWorkspace
        snapshots[workspaceId] = outcome
        let layout = projectedLayout(for: monitor, niriSnapshotsByWorkspace: snapshots)
        var frames: [WindowHandle: CGRect] = [:]
        for window in layout.allWindows {
            frames[window.handle] = window.overviewFrame
        }
        return frames
    }

    struct SelectedViewportAnchor {
        let handle: WindowHandle
        let midpointY: CGFloat
    }

    func rebuildProjectedLayouts(
        preservingSelectedAnchors anchors: [Monitor.ID: SelectedViewportAnchor] = [:],
        revealingSelection: Bool = true
    ) {
        guard let wmController else { return }

        let previousLayouts = layoutsByMonitor
        let monitors = wmController.workspaceManager.monitors

        if let selectedWindowHandle,
           overviewSnapshot.windows[selectedWindowHandle] == nil
        {
            self.selectedWindowHandle = nil
        }

        layoutsByMonitor = [:]
        for monitor in monitors {
            var layout = projectedLayout(
                for: monitor,
                niriSnapshotsByWorkspace: overviewSnapshot.niriSnapshotsByWorkspace
            )
            let viewportFrame = OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
            let previousOffset = previousLayouts[monitor.id]?.scrollOffset ?? 0
            layout.scrollOffset = OverviewLayoutCalculator.clampedScrollOffset(
                previousOffset,
                layout: layout,
                screenFrame: viewportFrame
            )
            restoreTabPreviews(from: previousLayouts[monitor.id], in: &layout)
            layoutsByMonitor[monitor.id] = layout
        }

        reconcileSelectedWindowHandle()

        if let activeInteractionMonitorId,
           layoutsByMonitor[activeInteractionMonitorId] == nil
        {
            self.activeInteractionMonitorId = nil
        }

        if activeInteractionMonitorId == nil {
            activeInteractionMonitorId = monitors.first?.id
        }

        restoreSelectedViewportAnchors(anchors)
        if revealingSelection {
            revealSelectedWindow(on: activeInteractionMonitorId)
        }
        settleRestFrames(targetWindow: nil)
    }

    func settleRestFrames(targetWindow: WindowHandle?) {
        guard let wmController else { return }
        let workspaceManager = wmController.workspaceManager
        let targetWorkspaceId = targetWindow.flatMap { workspaceManager.workspace(for: $0.id) }
        let targetMonitorId = targetWorkspaceId.flatMap { workspaceManager.monitorForWorkspace($0)?.id }
        for monitorId in layoutsByMonitor.keys {
            let anchorWorkspaceId = monitorId == targetMonitorId
                ? targetWorkspaceId
                : workspaceManager.activeWorkspace(on: monitorId)?.id
            mutateLayout(for: monitorId) { $0.settleRestFrames(anchorWorkspaceId: anchorWorkspaceId) }
        }
    }

    func projectedLayout(
        for monitor: Monitor,
        niriSnapshotsByWorkspace: [WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot]
    ) -> OverviewLayout {
        let workspaces = overviewSnapshot.workspaces.filter { $0.displayId == monitor.displayId }
        let workspaceIds = Set(workspaces.map(\.id))
        let localizedWindowData = overviewSnapshot.windows
            .filter { workspaceIds.contains($0.value.workspaceId) }
            .mapValues { windowData in
                OverviewWindowLayoutData(
                    token: windowData.token,
                    workspaceId: windowData.workspaceId,
                    title: windowData.title,
                    appName: windowData.appName,
                    appIcon: windowData.appIcon,
                    frame: OverviewLayoutCalculator.localizedFrame(windowData.frame, to: monitor.frame),
                    isNativeFullscreen: windowData.isNativeFullscreen,
                    floatingPreviewFrame: windowData.floatingPreviewFrame.map { OverviewLayoutCalculator.localizedFrame(
                        $0,
                        to: monitor.frame
                    ) }
                )
            }

        let viewportFrame = OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
        let layout = OverviewLayoutCalculator(
            screenFrame: viewportFrame,
            scale: scale,
            topSafeAreaInset: monitor.notchHeight
        ).calculateLayout(
            workspaces: workspaces,
            windows: localizedWindowData,
            niriSnapshotsByWorkspace: niriSnapshotsByWorkspace,
            searchQuery: searchQuery,
            monitorId: monitor.id
        )
        return layout
    }

    func canonicalLayout(preferredMonitorId: Monitor.ID? = nil) -> OverviewLayout? {
        let monitorId = preferredMonitorId
            ?? activeInteractionMonitorId
            ?? wmController?.workspaceManager.monitors.first?.id
        if let monitorId,
           let layout = layoutsByMonitor[monitorId]
        {
            return layout
        }
        return layoutsByMonitor.values.first
    }

    func captureSelectedViewportAnchors() -> [Monitor.ID: SelectedViewportAnchor] {
        guard let selectedWindowHandle else { return [:] }

        var anchors: [Monitor.ID: SelectedViewportAnchor] = [:]
        anchors.reserveCapacity(layoutsByMonitor.count)
        for (monitorId, layout) in layoutsByMonitor {
            guard let window = layout.window(for: selectedWindowHandle), window.matchesSearch else { continue }
            anchors[monitorId] = SelectedViewportAnchor(
                handle: selectedWindowHandle,
                midpointY: window.overviewFrame.midY - layout.scrollOffset
            )
        }
        return anchors
    }

    private func restoreSelectedViewportAnchors(_ anchors: [Monitor.ID: SelectedViewportAnchor]) {
        guard let selectedWindowHandle else { return }

        for (monitorId, anchor) in anchors where anchor.handle == selectedWindowHandle {
            mutateLayout(for: monitorId) { layout in
                guard let window = layout.window(for: selectedWindowHandle), window.matchesSearch else { return }
                let screenFrame = viewportFrame(for: monitorId)
                layout.scrollOffset = OverviewLayoutCalculator.clampedScrollOffset(
                    window.overviewFrame.midY - anchor.midpointY,
                    layout: layout,
                    screenFrame: screenFrame
                )
            }
        }
    }

    @discardableResult
    func revealSelectedWindow(on monitorId: Monitor.ID?) -> Bool {
        if let selection, selection.windowHandle == nil,
           let monitorId, var layout = layoutsByMonitor[monitorId],
           let frame = selection.frame(in: layout)
        {
            let offset = OverviewLayoutCalculator.scrollOffsetRevealing(
                targetFrame: frame,
                currentOffset: layout.scrollOffset,
                layout: layout,
                screenFrame: viewportFrame(for: monitorId)
            )
            guard offset != layout.scrollOffset else { return false }
            layout.scrollOffset = offset
            layoutsByMonitor[monitorId] = layout
            return true
        }
        guard let monitorId,
              let selectedWindowHandle,
              var layout = layoutsByMonitor[monitorId],
              let window = layout.window(for: selectedWindowHandle),
              window.matchesSearch
        else {
            return false
        }
        let revealedTab = !window.isDisplayed
        layout.revealTab(selectedWindowHandle)
        let revealedFrame = layout.window(for: selectedWindowHandle)?.overviewFrame ?? window.overviewFrame
        let scrollOffset = OverviewLayoutCalculator.scrollOffsetRevealing(
            targetFrame: revealedFrame,
            currentOffset: layout.scrollOffset,
            layout: layout,
            screenFrame: viewportFrame(for: monitorId)
        )
        guard revealedTab || scrollOffset != layout.scrollOffset else { return false }
        layout.scrollOffset = scrollOffset
        layoutsByMonitor[monitorId] = layout
        return true
    }

    func setSelectedWindowHandle(_ handle: WindowHandle?) {
        selectedWindowHandle = handle
    }

    private func reconcileSelectedWindowHandle() {
        guard let layout = canonicalLayout(preferredMonitorId: activeInteractionMonitorId) else {
            selectedWindowHandle = nil
            return
        }

        if searchQuery.isEmpty, let selection, selection.windowHandle == nil,
           selection.frame(in: layout) != nil { return }

        if let selectedWindowHandle,
           let selectedWindow = layout.window(for: selectedWindowHandle),
           selectedWindow.matchesSearch
        {
            return
        }

        selection = OverviewSearchFilter.firstMatchingWindow(in: layout).map { .window($0.handle) }
            ?? OverviewNavigation.selections(in: layout, searching: !searchQuery.isEmpty).first
    }

    private func mutateLayout(
        for monitorId: Monitor.ID,
        _ mutate: (inout OverviewLayout) -> Void
    ) {
        guard var layout = layoutsByMonitor[monitorId] else { return }
        mutate(&layout)
        layoutsByMonitor[monitorId] = layout
    }

    func viewportFrame(for monitorId: Monitor.ID) -> CGRect {
        guard let wmController,
              let monitor = wmController.workspaceManager.monitor(byId: monitorId)
        else {
            return .zero
        }
        return OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
    }

    func pointerLocation(
        from localPoint: CGPoint,
        on monitorId: Monitor.ID
    ) -> (monitorId: Monitor.ID, point: CGPoint) {
        guard let wmController else { return (monitorId, localPoint) }
        let global = globalPoint(from: localPoint, on: monitorId)
        guard let monitor = wmController.workspaceManager.monitors.first(where: { $0.frame.contains(global) }),
              monitor.id != monitorId,
              layoutsByMonitor[monitor.id] != nil
        else { return (monitorId, localPoint) }
        return (monitor.id, CGPoint(x: global.x - monitor.frame.minX, y: global.y - monitor.frame.minY))
    }

    func globalPoint(from localPoint: CGPoint, on monitorId: Monitor.ID) -> CGPoint {
        guard let wmController,
              let monitor = wmController.workspaceManager.monitor(byId: monitorId)
        else {
            return localPoint
        }
        return CGPoint(
            x: monitor.frame.minX + localPoint.x,
            y: monitor.frame.minY + localPoint.y
        )
    }
}

extension OverviewViewportProjection {
    private func restoreTabPreviews(from previous: OverviewLayout?, in layout: inout OverviewLayout) {
        guard let previous else { return }
        for section in previous.workspaceSections {
            for members in previous.tabbedWindowGroups(in: section.workspaceId) {
                if let handle = members.first(where: { previous.window(for: $0)?.isDisplayed == true }),
                   layout.window(for: handle)?.matchesSearch == true
                {
                    layout.revealTab(handle)
                }
            }
        }
    }

    func performSelectionNavigation(
        on monitorId: Monitor.ID?,
        resolveNextSelection: (OverviewLayout, OverviewSelection?) -> OverviewSelection?
    ) -> (changed: Bool, revealed: Bool) {
        let targetMonitorId = monitorId ?? activeInteractionMonitorId
        if let targetMonitorId {
            activeInteractionMonitorId = targetMonitorId
        }

        guard let layout = canonicalLayout(preferredMonitorId: targetMonitorId),
              let nextSelection = resolveNextSelection(layout, selection)
        else { return (false, false) }

        guard nextSelection != selection else { return (false, false) }
        selection = nextSelection
        return (true, revealSelectedWindow(on: targetMonitorId))
    }
}
