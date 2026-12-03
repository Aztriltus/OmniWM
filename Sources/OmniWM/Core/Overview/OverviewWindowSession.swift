// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewWindowSession {
    private let projection: OverviewViewportProjection
    private let ownedWindowRegistry: OwnedWindowRegistry
    private let motionPolicy: MotionPolicy
    var onLayoutsUpdated: (() -> Void)?
    var previewForHandle: ((WindowHandle) -> OverviewPreviewFrame?)?
    var wallpaperForDisplay: ((CGDirectDisplayID, Int) -> CGImage?)?
    /// The window under the pointer; its picture refreshes at the display's rate.
    private(set) var hoveredHandle: WindowHandle?

    /// Moves the dragged window to the pointer without touching any other window.
    func moveDraggedWindow(_ handle: WindowHandle, to frame: CGRect, on monitorId: Monitor.ID) {
        windows.first { $0.monitorId == monitorId }?.moveDraggedWindow(handle, to: frame)
    }

    private var windows: [OverviewWindow] = []
    private var windowsByDisplayId: [CGDirectDisplayID: OverviewWindow] = [:]
    private var magnificationWindow: OverviewWindow?
    var isTabPickerOpen: Bool {
        windows.contains(where: \.isTabPickerOpen)
    }

    init(
        projection: OverviewViewportProjection,
        ownedWindowRegistry: OwnedWindowRegistry,
        motionPolicy: MotionPolicy
    ) {
        self.projection = projection
        self.ownedWindowRegistry = ownedWindowRegistry
        self.motionPolicy = motionPolicy
    }

    var displayIds: [CGDirectDisplayID] {
        windows.map(\.displayId)
    }

    func updatePalette(_ palette: OverviewRenderPalette) {
        for window in windows { window.updatePalette(palette) }
    }

    func createWindows(controller: OverviewController, monitors: [Monitor], palette: OverviewRenderPalette) {
        closeWindows()

        for monitor in monitors {
            let window = OverviewWindow(monitor: monitor, palette: palette)
            window.previewForHandle = previewForHandle
            window.wallpaperForDisplay = wallpaperForDisplay

            window.onWindowSelected = { [weak controller, weak self] monitorId, handle in
                self?.projection.activeInteractionMonitorId = monitorId
                controller?.input.selectAndActivateWindow(handle)
            }
            window.onWindowClosed = { [weak controller, weak self] monitorId, handle in
                self?.projection.activeInteractionMonitorId = monitorId
                controller?.closeWindow(handle)
            }
            bindRibbonEvents(window, controller: controller)
            window.onWorkspaceSelected = { [weak controller, weak self] monitorId, workspaceId in
                self?.projection.activeInteractionMonitorId = monitorId
                controller?.activateWorkspace(workspaceId)
            }
            window.onDismiss = { [weak controller, weak self] monitorId in
                self?.projection.activeInteractionMonitorId = monitorId
                controller?.input.dismissToSelection(animated: true)
            }
            window.onScroll = { [weak controller] monitorId, delta in
                controller?.input.adjustScrollOffset(by: delta, on: monitorId)
            }
            window.onScrollEvent = { [weak controller] monitorId, event in
                controller?.input.handleScroll(event, on: monitorId)
            }
            window.onDragBegin = { [weak controller] monitorId, handle, start in
                controller?.drag.beginDrag(on: monitorId, handle: handle, startPoint: start)
            }
            window.onDragUpdate = { [weak controller] monitorId, point in
                controller?.drag.updateDrag(on: monitorId, at: point)
            }
            window.onDragEnd = { [weak controller] monitorId, point in
                controller?.drag.endDrag(on: monitorId, at: point)
            }
            window.onHoverChanged = { [weak self] handle in
                guard let self, hoveredHandle != handle else { return }
                hoveredHandle = handle
                onLayoutsUpdated?()
            }

            windows.append(window)
            windowsByDisplayId[monitor.displayId] = window
        }
    }

    private func bindRibbonEvents(_ window: OverviewWindow, controller: OverviewController) {
        window.onTabSelected = { [weak controller] monitorId, handle in
            controller?.input.selectTab(handle, on: monitorId)
        }
        window.onStripPan = { [weak controller] monitorId, point, delta in
            controller?.input.panStrip(at: point, by: delta, on: monitorId)
        }
    }

    func showWindows() {
        let primaryWindow = primaryOverviewWindow()

        if let primaryWindow {
            primaryWindow.show(asKeyWindow: true)
            ownedWindowRegistry.register(
                primaryWindow,
                surfaceId: "overview-\(String(describing: primaryWindow.monitorId))",
                policy: SurfacePolicy(
                    kind: .overview,
                    hitTestPolicy: .interactive,
                    capturePolicy: .included,
                    suppressesManagedFocusRecovery: true
                )
            )
        }

        for window in windows where primaryWindow == nil || window !== primaryWindow {
            window.show(asKeyWindow: false)
            ownedWindowRegistry.register(
                window,
                surfaceId: "overview-\(String(describing: window.monitorId))",
                policy: SurfacePolicy(
                    kind: .overview,
                    hitTestPolicy: .interactive,
                    capturePolicy: .included,
                    suppressesManagedFocusRecovery: true
                )
            )
        }
    }

    func primaryOverviewWindow() -> OverviewWindow? {
        guard let primaryMonitorId = projection.activeInteractionMonitorId ?? windows.first?.monitorId
        else { return nil }
        return windows.first(where: { $0.monitorId == primaryMonitorId })
    }

    func magnify(_ pinch: OverviewPinch) -> Bool {
        if case let .began(screenPoint, _) = pinch {
            magnificationWindow = windows.first { $0.isVisible && $0.frame.contains(screenPoint) }
        }
        guard let magnificationWindow else { return false }
        switch pinch {
        case .ended,
             .cancelled:
            self.magnificationWindow = nil
        case .began,
             .changed:
            break
        }
        magnificationWindow.magnify(pinch)
        return true
    }

    func closeWindows() {
        hoveredHandle = nil
        magnificationWindow = nil
        for window in windows {
            ownedWindowRegistry.unregister(surfaceId: "overview-\(String(describing: window.monitorId))")
            window.hide()
            window.close()
        }
        windows.removeAll()
        windowsByDisplayId.removeAll(keepingCapacity: true)
    }

    func updateWindowDisplays(
        state: OverviewState,
        palette: OverviewRenderPalette? = nil,
        update: OverviewLayoutUpdate = .preserve,
        on monitorId: Monitor.ID? = nil
    ) {
        for window in windows {
            let layout = projection.displayedLayout(for: window.monitorId) ?? .init()
            window.updateLayout(
                layout,
                state: state,
                searchQuery: projection.searchQuery,
                selectedWindowHandle: projection.selectedWindowHandle,
                palette: palette,
                animationsEnabled: motionPolicy.animationsEnabled,
                selection: projection.selection,
                update: monitorId == nil || monitorId == window.monitorId ? update : .preserve
            )
        }
        onLayoutsUpdated?()
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, for handle: WindowHandle) {
        for window in windows where projection.layoutsByMonitor[window.monitorId]?.window(for: handle) != nil {
            window.updatePreview(frame, for: handle, animated: motionPolicy.animationsEnabled)
        }
    }

    func installAnimation(
        _ transition: OverviewNativeTransition,
        on displayId: CGDirectDisplayID,
        completion: OverviewAnimationCompletion
    ) -> Bool {
        windowsByDisplayId[displayId]?.installAnimation(transition, completion: completion) ?? false
    }

    func cancelAnimations() {
        for window in windows { window.cancelAnimation() }
    }

    func presentProgress(_ progress: Double) {
        for window in windows { window.presentProgress(progress) }
    }
}
