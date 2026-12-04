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
    var onDesktopTilePicked: ((Monitor.ID, WorkspaceDescriptor.ID) -> Void)?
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
            // Non-activating: clicks reach the cards without the app becoming active, so opening and closing
            // Overview make no app-activation round trip to the window server. Keys come from an event tap.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        configurePanel()
        bindOverlayEvents()
    }

    private func configurePanel() {
        title = String(localized: "Overview")
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        // The overlay sets the pointer itself (drags); no cursor rects, so AppKit's cursor-rect machinery never runs for
        // this panel. Its tracking area is `.activeAlways`, so hover works without the panel being key.
        disableCursorRects()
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
        overlayView.onDesktopTilePicked = { [weak self] workspaceId in
            guard let self else { return }
            self.onDesktopTilePicked?(self.monitor.id, workspaceId)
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

    /// Only in the keyboard fallback (`OverviewKeyboardInputPolicy`): otherwise a click on a card would make the
    /// panel key, and becoming key runs AppKit's cursor update, a synchronous window-server query measured at
    /// hundreds of milliseconds. Keys come from the keyboard event tap instead.
    private(set) var allowsKey = false

    override var canBecomeKey: Bool {
        allowsKey
    }

    override var canBecomeMain: Bool {
        false
    }

    /// Set while the panel sits ordered in, transparent and click-through, waiting for an open that a touch-down
    /// suggested (`orderInTransparent`).
    private(set) var isStandingBy = false
    private var standbyGeneration: UInt64 = 0

    /// Shows the panel for a session. It never becomes key here; only the keyboard fallback makes it key, after the
    /// zoom has settled (`makeKeyWithoutActivating`). When the panel was ordered in at touch-down this is a change of alpha only.
    func show() {
        isStandingBy = false
        alphaValue = 1
        ignoresMouseEvents = false
        if frame != monitor.frame { setFrame(monitor.frame, display: false) }
        let bounds = CGRect(origin: .zero, size: monitor.frame.size)
        if overlayView.frame != bounds { overlayView.frame = bounds }
        if !isVisible { orderFrontRegardless() }
    }

    /// The keyboard fallback (Secure Event Input on, or no keyboard tap): takes keyboard input without activating the
    /// app (a non-activating panel), so Escape, arrows and typing reach Overview while the app the user was in stays
    /// active.
    func makeKeyWithoutActivating() {
        guard isVisible, !isKeyWindow else { return }
        allowsKey = true
        makeKey()
        makeFirstResponder(overlayView)
    }

    /// Orders the panel in fully transparent and click-through, ahead of an open the fingers suggest, so the open
    /// itself only changes its alpha. Out again after `lifetime` unless a session took it. The app is left out of
    /// every capture it makes, and a transparent click-through panel draws nothing and takes no input.
    func orderInTransparent(lifetime: Duration) {
        guard !isVisible else { return }
        isStandingBy = true
        standbyGeneration &+= 1
        let generation = standbyGeneration
        alphaValue = 0
        ignoresMouseEvents = true
        if frame != monitor.frame { setFrame(monitor.frame, display: false) }
        orderFrontRegardless()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: lifetime)
            guard let self, isStandingBy, standbyGeneration == generation else { return }
            endStandby()
        }
    }

    private func endStandby() {
        isStandingBy = false
        orderOut(nil)
        alphaValue = 1
        ignoresMouseEvents = false
    }

    func hide() {
        isStandingBy = false
        allowsKey = false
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
