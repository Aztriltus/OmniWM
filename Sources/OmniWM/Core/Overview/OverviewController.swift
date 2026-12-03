// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class OverviewController {
    private(set) weak var wmController: WMController?
    let motionPolicy: MotionPolicy
    private let environment: OverviewEnvironment

    private(set) var state: OverviewState = .closed {
        didSet {
            if state.isOpen != oldValue.isOpen { onVisibilityChanged?() }
            if state.isAnimating != oldValue.isAnimating { updateFrameClock() }
        }
    }

    var onVisibilityChanged: (() -> Void)?
    private let overviewSnapshot: OverviewSnapshot
    let drag: OverviewDragSession
    private let mutationSession: OverviewMutationSession
    private let structuralActions: OverviewStructuralActions
    private let projection: OverviewViewportProjection
    var selectedWindowHandle: WindowHandle? {
        projection.selectedWindowHandle
    }

    var activeInteractionMonitorId: Monitor.ID? {
        projection.activeInteractionMonitorId
    }

    private var presentation: OverviewPresentation

    private let thumbnailCapture: OverviewThumbnailCapture
    private let stills: OverviewStillCapture
    let recorder: OverviewSessionRecorder
    let windowSession: OverviewWindowSession
    private(set) var animator: OverviewAnimator?

    let focusSession: OverviewFocusSession
    private let inputSession: OverviewInputSession
    let input: OverviewInputHandler

    var onPrepareActivation: ((WindowHandle, WorkspaceDescriptor.ID) -> Void)?
    var onActivateWindow: ((WindowHandle, WorkspaceDescriptor.ID) -> Void)?
    var onActivateWorkspace: ((WorkspaceDescriptor.ID) -> Bool)?
    var onCloseWindow: ((WindowHandle) -> Bool)?
    private let wallpaperCache = OverviewWallpaperCache()
    private var stillsPending = false
    private var onStillsReady: (() -> Void)?
    private var openGeneration: UInt64 = 0
    var isOpen: Bool {
        state.isOpen
    }

    init(
        wmController: WMController,
        motionPolicy: MotionPolicy,
        environment: OverviewEnvironment = .init(),
        ownedWindowRegistry: OwnedWindowRegistry = .shared,
        previewCapture: OverviewThumbnailCapture? = nil,
        animationInstaller: OverviewAnimator.AnimationInstaller? = nil,
        animationMediaTimeProvider: @escaping OverviewAnimator.MediaTimeProvider = CACurrentMediaTime
    ) {
        presentation = OverviewPresentation(zoom: wmController.overviewZoom)
        let windowFacts = OverviewWindowFacts(wmController: wmController, environment: environment)
        structuralActions = OverviewStructuralActions(wmController: wmController, windowFacts: windowFacts)
        overviewSnapshot = OverviewSnapshot(wmController: wmController, facts: windowFacts)
        projection = OverviewViewportProjection(
            wmController: wmController,
            snapshot: overviewSnapshot,
            scale: presentation.configuredScale
        )
        focusSession = OverviewFocusSession(
            wmController: wmController,
            environment: environment,
            projection: projection,
            snapshot: overviewSnapshot
        )
        mutationSession = OverviewMutationSession(
            wmController: wmController,
            projection: projection,
            windowFacts: windowFacts,
            structuralActions: structuralActions
        )
        windowSession = OverviewWindowSession(
            projection: projection,
            ownedWindowRegistry: ownedWindowRegistry,
            motionPolicy: motionPolicy
        )
        drag = OverviewDragSession(
            projection: projection,
            snapshot: overviewSnapshot,
            windowSession: windowSession,
            structuralActions: structuralActions,
            mutationSession: mutationSession
        )
        thumbnailCapture = previewCapture ?? OverviewThumbnailCapture(
            maximumRetainedBytes: OverviewCapturePolicy.budgetBytes(displayPixels: Self.largestDisplayPixels())
        )
        stills = OverviewStillCapture()
        recorder = OverviewSessionRecorder()
        input = OverviewInputHandler(
            projection: projection,
            windowSession: windowSession,
            snapshot: overviewSnapshot
        )
        self.wmController = wmController
        self.motionPolicy = motionPolicy
        self.environment = environment
        inputSession = OverviewInputSession(environment: environment, wmController: wmController)
        connectSession(animationInstaller: animationInstaller, animationMediaTimeProvider: animationMediaTimeProvider)
    }

    private func connectSession(
        animationInstaller: OverviewAnimator.AnimationInstaller?,
        animationMediaTimeProvider: @escaping OverviewAnimator.MediaTimeProvider
    ) {
        drag.connect(overview: self)
        focusSession.connect(overview: self)
        mutationSession.connect(overview: self)
        animator = OverviewAnimator(
            controller: self,
            animationInstaller: animationInstaller,
            mediaTimeProvider: animationMediaTimeProvider
        )
        input.connect(controller: self)
        windowSession.onLayoutsUpdated = { [weak self] in
            self?.updatePreviewVisibility()
        }
        windowSession.previewForHandle = { [weak thumbnailCapture] handle in
            thumbnailCapture?.preview(for: handle)
        }
        windowSession.wallpaperForDisplay = { [weak wallpaperCache] displayId, maxPixelSize in
            wallpaperCache?.image(for: displayId, maxPixelSize: maxPixelSize)
        }
        thumbnailCapture.onPreview = { [weak windowSession] handle, frame in
            windowSession?.updatePreview(frame, for: handle)
        }
        thumbnailCapture.onCaptureStarted = { [weak self] in self?.environment.onThumbnailCaptureStarted() }
    }

    isolated deinit {
        endOwnedSession()
        cleanup()
    }
}

extension OverviewController {
    func performStructuralHotkey(_ command: ShortcutAction, selectedHandle: WindowHandle) -> StructuralMutationOutcome? {
        structuralActions.performStructuralHotkey(command, selectedHandle: selectedHandle)
    }

    @discardableResult
    func executeStructuralHotkey(
        _ command: ShortcutAction,
        selectedHandle: WindowHandle
    ) -> StructuralMutationOutcome? {
        let outcome = performStructuralHotkey(command, selectedHandle: selectedHandle)
        if let outcome, case let .changed(mutation) = outcome {
            mutationSession.completeStructuralMutation(mutation)
        }
        return outcome
    }

    /// The longest a keyboard open waits for the full-resolution stills before zooming anyway.
    static let stillsWaitLimit: Duration = .milliseconds(120)

    func open() {
        guard beginOpening() else { return }
        activateForInteraction()
        guard motionPolicy.animationsEnabled else { return }
        // The zoom starts at full size, so it waits (briefly) for the full-size stills rather than upscaling.
        let generation = openGeneration
        var started = false
        let start = { [weak self] in
            guard let self, !started, generation == openGeneration, case .opening = state,
                  animator?.isTracking != true, animator?.isAnimating != true
            else { return }
            started = true
            animator?.startOpenAnimation(displayIds: windowSession.displayIds)
        }
        if stillsPending {
            onStillsReady = start
            Task { @MainActor in
                try? await Task.sleep(for: Self.stillsWaitLimit)
                start()
            }
        } else {
            start()
        }
    }

    func beginOpening() -> Bool {
        guard case .closed = state, wmController != nil else { return false }

        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingPostCloseHandoffValidity = nil

        prepareOpenState()
        windowSession.createWindows(
            controller: self,
            monitors: wmController?.workspaceManager.monitors ?? [],
            palette: presentation.renderPalette
        )
        beginOwnedSession()

        if motionPolicy.animationsEnabled {
            state = .opening
        } else {
            state = .open
            animator?.settle(at: 1)
        }

        updateWindowDisplays()
        windowSession.showWindows()
        beginMeasuredSession()
        return true
    }

    private func beginMeasuredSession() {
        openGeneration &+= 1
        let monitor = projection.activeInteractionMonitorId.flatMap { wmController?.workspaceManager.monitor(byId: $0) }
            ?? wmController?.workspaceManager.monitors.first
        let screen = NSScreen.screens.first { $0.displayId == monitor?.displayId }
        let scale = screen?.backingScaleFactor ?? 2
        let size = monitor.map { CGSize(width: $0.frame.width * scale, height: $0.frame.height * scale) } ?? .zero
        recorder.begin(
            windowCount: overviewSnapshot.windows.count,
            displaySize: size,
            refreshRate: screen?.maximumFramesPerSecond ?? 60
        )
        takeStills()
        updateFrameClock()
    }

    /// Full-resolution stills of every window on screen and drawn-size stills of the parked ones, taken before the
    /// zoom so it never shows an upscaled picture.
    func takeStills(forClosing closing: Bool = false) {
        guard let wmController else { return }
        var requests: [OverviewPreviewRequest] = []
        for monitor in wmController.workspaceManager.monitors {
            guard let layout = projection.layoutsByMonitor[monitor.id] else { continue }
            let viewport = OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
            let scale = NSScreen.screens.first { $0.displayId == monitor.displayId }?.backingScaleFactor ?? 2
            for window in layout.allWindows where window.isDisplayed {
                let drawn = OverviewThumbnailSizing.drawnSize(for: window, viewportFrame: viewport, transitioning: true)
                let windowSize = window.originalFrame.size.hasFinitePositiveDimensions()
                    ? window.originalFrame.size : drawn
                let pixels = OverviewCapturePolicy.requestedPixels(
                    drawnSize: drawn, backingScale: scale, windowSize: windowSize
                )
                requests.append(OverviewPreviewRequest(
                    handle: window.handle, pixelWidth: pixels.width, pixelHeight: pixels.height
                ))
            }
        }
        if !closing { stillsPending = !requests.isEmpty }
        stills.capture(
            requests,
            deliver: { [weak self] handle, frame in
                guard let self, state.isOpen, overviewSnapshot.windows[handle] != nil else { return }
                thumbnailCapture.offerStill(frame, for: handle)
            },
            completion: { [weak self] in
                guard let self, !closing else { return }
                stillsPending = false
                if let milliseconds = stills.lastBatchMilliseconds { recorder.stills(milliseconds: milliseconds) }
                let ready = onStillsReady
                onStillsReady = nil
                ready?()
            }
        )
    }

    private func updateFrameClock() {
        if state.isAnimating {
            let displayId = projection.activeInteractionMonitorId
                .flatMap { wmController?.workspaceManager.monitor(byId: $0)?.displayId }
            recorder.startFrameClock(on: NSScreen.screens.first { $0.displayId == displayId } ?? NSScreen.main)
        } else {
            recorder.stopFrameClock()
        }
    }

    private static func largestDisplayPixels() -> OverviewCapturePolicy.PixelSize {
        let largest = NSScreen.screens.max {
            $0.frame.width * $0.frame.height * $0.backingScaleFactor < $1.frame.width * $1.frame.height * $1
                .backingScaleFactor
        }
        guard let largest else { return OverviewCapturePolicy.PixelSize(width: 3_840, height: 2_160) }
        let scale = largest.backingScaleFactor
        return OverviewCapturePolicy.PixelSize(
            width: Int(largest.frame.width * scale),
            height: Int(largest.frame.height * scale)
        )
    }

    func resumeOpening() {
        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingDismissReason = .cancel
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
        state = motionPolicy.animationsEnabled ? .opening : .open
        projection.settleRestFrames(targetWindow: nil)
        updateWindowDisplays()
    }

    func prepareOpenState() {
        guard let wmController else { return }

        projection.activeInteractionMonitorId = wmController.monitorForInteraction()?.id
        presentation = OverviewPresentation(zoom: wmController.overviewZoom)
        projection.scale = presentation.configuredScale
        overviewSnapshot.build()

        let manager = wmController.workspaceManager
        if let focusedHandle = manager.selectedManagedToken.flatMap({ manager.handle(for: $0) }),
           overviewSnapshot.windows[focusedHandle] != nil
        {
            projection.selectedWindowHandle = focusedHandle
        }

        projection.rebuildProjectedLayouts()
    }

    func updateSettings() {
        guard let wmController else { return }

        let (scaleChanged, appearanceChanged) = presentation.update(zoom: wmController.overviewZoom)

        guard state.isOpen else {
            projection.scale = presentation.configuredScale
            return
        }
        guard scaleChanged || appearanceChanged else { return }

        if scaleChanged {
            let anchors = projection.captureSelectedViewportAnchors()
            projection.scale = presentation.configuredScale
            projection.rebuildProjectedLayouts(preservingSelectedAnchors: anchors)
            updateWindowDisplays(palette: appearanceChanged ? presentation.renderPalette : nil)
        } else {
            windowSession.updatePalette(presentation.renderPalette)
        }
    }

    func dismiss(
        reason: OverviewDismissReason = .cancel,
        targetWindow: WindowHandle? = nil,
        animated: Bool
    ) {
        switch state {
        case .closed:
            return
        case .closing:
            if reason == .externalDeactivation {
                focusSession.pendingDismissReason = .externalDeactivation
                focusSession.pendingFocusTargetWindow = nil
                focusSession.pendingPostCloseHandoffValidity = nil
            }
            return
        case .opening,
             .open:
            break
        }

        if hasActiveDragSession {
            drag.cancelDrag()
        }

        commitOverviewPans()
        let resolvedTargetWindow = reason == .selection ? targetWindow : nil
        if let resolvedTargetWindow {
            prepareActivation(resolvedTargetWindow)
        }
        focusSession.pendingDismissReason = reason
        focusSession.pendingFocusTargetWindow = resolvedTargetWindow
        focusSession.pendingPostCloseHandoffValidity = focusSession.currentPostCloseHandoffValidity()

        projection.settleRestFrames(targetWindow: resolvedTargetWindow)
        state = .closing(targetWindow: resolvedTargetWindow)
        updateWindowDisplays()
        // The zoom back ends at full size: fresh full-size stills replace the card-size frames as they arrive.
        if animated, motionPolicy.animationsEnabled { takeStills(forClosing: true) }

        if animated && motionPolicy.animationsEnabled {
            animator?.startCloseAnimation(
                targetWindow: resolvedTargetWindow,
                displayIds: windowSession.displayIds
            )
        } else {
            completeCloseTransition(targetWindow: resolvedTargetWindow)
        }
    }

    func commitOverviewPans() {
        guard let wmController else { return }
        let pans = projection.drainStripPans()
        guard !pans.isEmpty else { return }
        let affected = wmController.niriLayoutHandler.commitOverviewPans(pans)
        overviewSnapshot.refresh(affectedWorkspaceIds: affected, settledNiriFrames: true)
        projection.rebuildProjectedLayouts(revealingSelection: false)
    }

    func refreshCachedOverviewProjection(
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>,
        selectedHandle: WindowHandle? = nil,
        settledNiriFrames: Bool = false,
        revealingSelection: Bool = true,
        preservingViewport: Bool = false,
        update: OverviewLayoutUpdate = .preserve
    ) {
        guard state.isOpen, let wmController else { return }
        environment.onCachedProjectionRefreshed(affectedWorkspaceIds)
        // A committed drop's preview gives way to the committed layout, which is the same arrangement.
        if !drag.isActive { projection.dragArrangement = nil }
        let workspaceManager = wmController.workspaceManager
        let selected = selectedHandle ?? projection.selectedWindowHandle
        let preservesViewport = preservingViewport && selected.map {
            overviewSnapshot.windows[$0]?.workspaceId == workspaceManager.workspace(for: $0.id)
        } == true
        let anchors = preservesViewport ? [:] : projection.captureSelectedViewportAnchors()
        let stripViewportOrigins = preservesViewport
            ? projection.captureStripViewportOrigins(in: affectedWorkspaceIds)
            : [:]

        overviewSnapshot.refresh(affectedWorkspaceIds: affectedWorkspaceIds, settledNiriFrames: settledNiriFrames)

        if let selectedHandle,
           overviewSnapshot.windows[selectedHandle] != nil,
           workspaceManager.entry(for: selectedHandle) != nil
        {
            projection.selectedWindowHandle = selectedHandle
        }
        projection.rebuildProjectedLayouts(
            preservingSelectedAnchors: anchors,
            preservingStripViewportOrigins: stripViewportOrigins,
            revealingSelection: revealingSelection && !preservesViewport
        )
        windowSession.updateWindowDisplays(state: state, update: update)
    }

    private func updateWindowDisplays(palette: OverviewRenderPalette? = nil) {
        windowSession.updateWindowDisplays(state: state, palette: palette)
    }

    private func updatePreviewVisibility() {
        let represented = Set(overviewSnapshot.windows.keys)
        switch state {
        case .closed:
            return
        case .closing:
            thumbnailCapture.reconcile(represented: represented, visible: [])
            return
        case .opening,
             .open:
            break
        }
        guard let wmController, !windowSession.displayIds.isEmpty else {
            thumbnailCapture.reconcile(represented: represented, visible: [])
            return
        }
        let screens = NSScreen.screens
        var hot: Set<WindowHandle> = []
        if let hovered = windowSession.hoveredHandle { hot.insert(hovered) }
        if let dragged = drag.draggedHandle { hot.insert(dragged) }
        let transitioning = state.isAnimating || animator?.isTracking == true
        thumbnailCapture.holdsSharperPictures = transitioning
        let underPressure = thumbnailCapture.coordinator.isUnderMemoryPressure
        let projections: [OverviewPreviewProjection] = wmController.workspaceManager.monitors.compactMap { monitor in
            guard let layout = projection.displayedLayout(for: monitor.id) else { return nil }
            let screen = screens.first { $0.displayId == monitor.displayId }
            return OverviewPreviewProjection(
                layout: layout,
                viewportFrame: OverviewLayoutCalculator.viewportFrame(for: monitor.frame),
                backingScaleFactor: screen?.backingScaleFactor ?? 1,
                refreshRate: screen?.maximumFramesPerSecond ?? 60,
                transitioning: transitioning,
                hotHandles: hot,
                underMemoryPressure: underPressure
            )
        }
        let requests = OverviewThumbnailSizing.captureRequests(projections: projections)
        thumbnailCapture.reconcile(represented: represented, visible: requests, prioritizing: selectedWindowHandle)
    }

    func onAnimationComplete(state: OverviewState) {
        self.state = state
        updateWindowDisplays()
    }

    func completeCloseTransition(targetWindow: WindowHandle?) {
        guard state.isOpen else { return }
        let rememberedZoom = Double(projection.scale)
        focusSession.completeCloseTransition(targetWindow: targetWindow) {
            animator?.settle(at: 0)
            stills.cancel()
            stillsPending = false
            onStillsReady = nil
            state = .closed
            recorder.end()
            wmController?.overviewZoom = rememberedZoom
            cleanup()
            endOwnedSession()
            updateWindowDisplays()
        }
        wmController?.layoutRefreshController.collectUnusedWorkspacesIfIdle()
    }

    func handleManagedWindowRemoved(_ entry: WindowState) {
        guard state.isOpen else { return }
        guard let removedHandle = overviewSnapshot.windows.first(where: { $0.value.token == entry.token })?.key else {
            return
        }
        if drag.draggedHandle === removedHandle { drag.cancelDrag() }
        thumbnailCapture.remove(handle: removedHandle)
        let visibleOrder = projection.canonicalLayout()?.allWindows
            .filter(\.matchesSearch)
            .map(\.handle) ?? []
        guard overviewSnapshot.remove(removedHandle) != nil else { return }

        var nextSelection = projection.selectedWindowHandle
        if projection.selectedWindowHandle == removedHandle {
            nextSelection = OverviewNavigation.selectionAfterRemoving(
                removedHandle,
                from: visibleOrder,
                availableHandles: Set(overviewSnapshot.windows.keys)
            )
            projection.selectedWindowHandle = nextSelection
        }
        if focusSession.pendingFocusTargetWindow == removedHandle {
            focusSession.pendingFocusTargetWindow = nextSelection
        }

        refreshCachedOverviewProjection(
            affectedWorkspaceIds: [entry.workspaceId],
            selectedHandle: nextSelection
        )
    }

    func beginOwnedSession() {
        focusSession.capturePreviousFrontmostApplication()
        inputSession.start(
            inputHandler: input,
            onResignActive: { [weak self] in self?.handleApplicationDidResignActive() },
            onDisplayChange: { [weak self] in self?.completeCloseTransition(targetWindow: nil) }
        )
        focusSession.pendingDismissReason = .cancel
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
    }

    func activateForInteraction() {
        environment.activateOmniWM()
        guard let window = windowSession.primaryOverviewWindow() else { return }
        inputSession.claimKeyboard()
        window.show(asKeyWindow: true)
    }


    func handleApplicationDidResignActive() {
        guard state.isOpen else { return }
        inputSession.releaseKeyboard()
        dismiss(reason: .externalDeactivation, animated: true)
    }

    private func cleanup() {
        thumbnailCapture.clear()
        wallpaperCache.clear()
        input.reset()
        projection.searchQuery = ""
        projection.scale = 1.0
        projection.selectedWindowHandle = nil
        projection.activeInteractionMonitorId = nil
        overviewSnapshot.reset()
        projection.resetLayouts()
        drag.reset()
        mutationSession.reset()
        windowSession.closeWindows()
    }

    private func endOwnedSession() {
        inputSession.stop()
        focusSession.previousFrontmostApplicationPID = nil
        focusSession.pendingDismissReason = .cancel
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
    }

    var hasActiveDragSession: Bool {
        drag.isActive
    }

    /// A drag began or ended: the dragged window's picture runs hot while it is held.
    func dragDidChange() {
        updatePreviewVisibility()
    }
}
