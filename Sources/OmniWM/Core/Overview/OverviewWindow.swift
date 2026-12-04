// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
final class OverviewWindow: NSPanel {
    private let overlayView: OverviewView
    private let monitor: Monitor

    var monitorId: Monitor.ID {
        monitor.id
    }

    var displayId: CGDirectDisplayID {
        monitor.displayId
    }

    var onWindowSelected: ((Monitor.ID, WindowHandle) -> Void)?
    var onWindowClosed: ((Monitor.ID, WindowHandle) -> Void)?
    var onTabSelected: ((Monitor.ID, WindowHandle) -> Void)?
    var onWorkspaceSelected: ((Monitor.ID, WorkspaceDescriptor.ID) -> Void)?
    var onDismiss: ((Monitor.ID) -> Void)?
    var onDragBegin: ((Monitor.ID, WindowHandle, CGPoint) -> Void)?
    var onDragUpdate: ((Monitor.ID, CGPoint) -> Void)?
    var onDragEnd: ((Monitor.ID, CGPoint) -> Void)?
    var onTileDragBegin: ((Monitor.ID, CGPoint) -> Void)?
    var onTileDragUpdate: ((Monitor.ID, CGPoint) -> Void)?
    var onTileDragEnd: ((Monitor.ID, CGPoint) -> Void)?
    var onHoverChanged: ((WindowHandle?) -> Void)? {
        get { overlayView.onHoverChanged }
        set { overlayView.onHoverChanged = newValue }
    }
    var previewForHandle: ((WindowHandle) -> OverviewPreviewFrame?)? {
        get { overlayView.layerRenderer.previewForHandle }
        set { overlayView.layerRenderer.previewForHandle = newValue }
    }

    var wallpaperForDisplay: ((CGDirectDisplayID, Int) -> CGImage?)? {
        get { overlayView.layerRenderer.wallpaperForDisplay }
        set { overlayView.layerRenderer.wallpaperForDisplay = newValue }
    }

    init(monitor: Monitor, palette: OverviewRenderPalette = .default) {
        self.monitor = monitor
        overlayView = OverviewView(frame: .zero, displayId: monitor.displayId, palette: palette)

        super.init(
            contentRect: monitor.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        configurePanel()
        bindOverlayEvents()
    }

    private func configurePanel() {
        title = String(localized: "Overview")
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        ignoresMouseEvents = false
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true

        // The real wallpaper, dimmed, is drawn by the overlay itself: no blur behind the windows.
        let bounds = CGRect(origin: .zero, size: monitor.frame.size)
        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        contentView = overlayView
    }

    private func bindOverlayEvents() {
        bindRibbonEvents()
        overlayView.onWindowSelected = { [weak self] handle in
            guard let self else { return }
            self.onWindowSelected?(self.monitor.id, handle)
        }
        overlayView.onWindowClosed = { [weak self] handle in
            guard let self else { return }
            self.onWindowClosed?(self.monitor.id, handle)
        }
        overlayView.onWorkspaceSelected = { [weak self] workspaceId in
            guard let self else { return }
            self.onWorkspaceSelected?(self.monitor.id, workspaceId)
        }
        overlayView.onDismiss = { [weak self] in
            guard let self else { return }
            self.onDismiss?(self.monitor.id)
        }
        overlayView.onDragBegin = { [weak self] handle, start in
            guard let self else { return }
            self.onDragBegin?(self.monitor.id, handle, start)
        }
        overlayView.onDragUpdate = { [weak self] point in
            guard let self else { return }
            self.onDragUpdate?(self.monitor.id, point)
        }
        overlayView.onDragEnd = { [weak self] point in
            guard let self else { return }
            self.onDragEnd?(self.monitor.id, point)
        }
        overlayView.onTileDragBegin = { [weak self] point in
            guard let self else { return }
            self.onTileDragBegin?(self.monitor.id, point)
        }
        overlayView.onTileDragUpdate = { [weak self] point in
            guard let self else { return }
            self.onTileDragUpdate?(self.monitor.id, point)
        }
        overlayView.onTileDragEnd = { [weak self] point in
            guard let self else { return }
            self.onTileDragEnd?(self.monitor.id, point)
        }
    }

    private func bindRibbonEvents() {
        overlayView.onTabSelected = { [weak self] handle in
            guard let self else { return }
            self.onTabSelected?(self.monitor.id, handle)
        }
    }

    /// Whether this panel was made for `monitor` as it is now.
    func matches(_ monitor: Monitor) -> Bool {
        self.monitor.id == monitor.id && self.monitor.displayId == monitor.displayId && self.monitor.frame == monitor.frame
    }

    /// Orders the panel in once, fully transparent and click-through, so its backing store and layer tree exist,
    /// then out again on the next turn of the run loop.
    func prewarm() {
        guard !isVisible else { return }
        overlayView.prewarmCards()
        alphaValue = 0
        ignoresMouseEvents = true
        setFrame(monitor.frame, display: false)
        orderFrontRegardless()
        overlayView.displayIfNeeded()
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            // A session may have started meanwhile: it owns the panel from here.
            guard alphaValue == 0 else { return }
            orderOut(nil)
            alphaValue = 1
            ignoresMouseEvents = false
        }
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    func show(asKeyWindow: Bool) {
        alphaValue = 1
        ignoresMouseEvents = false
        setFrame(monitor.frame, display: false)
        overlayView.frame = CGRect(origin: .zero, size: monitor.frame.size)
        if asKeyWindow {
            makeKeyAndOrderFront(nil)
            makeFirstResponder(overlayView)
        } else {
            orderFrontRegardless()
        }
    }

    func hide() {
        orderOut(nil)
        overlayView.cancelAnimation()
        overlayView.clearPreviews()
        overlayView.resetInteraction()
    }

    func magnify(_ pinch: OverviewPinch) {
        overlayView.magnify(pinch.mapPoint { overlayView.convert(convertPoint(fromScreen: $0), from: nil) })
    }

    func updateLayout(
        _ layout: OverviewLayout,
        state: OverviewState,
        searchQuery: String,
        selectedWindowHandle: WindowHandle?,
        palette: OverviewRenderPalette? = nil,
        animationsEnabled: Bool = true,
        selection: OverviewSelection? = nil,
        update: OverviewLayoutUpdate = .preserve
    ) {
        overlayView.updateLayout(
            layout,
            state: state,
            searchQuery: searchQuery,
            selectedWindowHandle: selectedWindowHandle,
            palette: palette,
            animationsEnabled: animationsEnabled,
            selection: selection,
            update: update
        )
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, for handle: WindowHandle, animated: Bool = true) {
        overlayView.updatePreview(frame, for: handle, animated: animated)
    }

    func moveDraggedWindow(_ handle: WindowHandle, to frame: CGRect) {
        overlayView.moveDraggedWindow(handle, to: frame)
    }

    func installAnimation(_ transition: OverviewNativeTransition, completion: OverviewAnimationCompletion) -> Bool {
        overlayView.installAnimation(transition, completion: completion)
    }

    func cancelAnimation() {
        overlayView.cancelAnimation()
    }

    func presentProgress(_ progress: Double) {
        overlayView.presentProgress(progress)
    }

    func updatePalette(_ palette: OverviewRenderPalette) {
        overlayView.updatePalette(palette)
    }
}
