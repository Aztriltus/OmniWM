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
            OverviewScreenCaptureGate.noteOverviewState(state)
            if state.isClosing || !state.isOpen { stopKeyInput() }
            if case .open = state { makePanelKeyIfNeeded() }
            if state.isOpen != oldValue.isOpen { visibilityChanged() }
            if case .open = state, visibilityChangePending { visibilityChanged() }
            if state.isAnimating != oldValue.isAnimating {
                updateFrameClock()
                updateTransitionQuietPeriod()
            }
            recorder.transitionChanged(active: state.isAnimating, closing: isZoomingBack || state.isClosing)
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
    /// A session closed; the warm display capture follows the screen Overview was last used on.
    var onSessionEnded: (() -> Void)?
    private let wallpaperCache = OverviewWallpaperCache()
    private var stillsPending = false
    private var onStillsReady: (() -> Void)?
    private var openGeneration: UInt64 = 0
    /// The windows waiting for their rectangle of the display picture, with the frame each had when it was taken.
    private var pendingDisplayCrops: [(handle: WindowHandle, frame: CGRect)] = []
    private var pendingDisplayFrame = CGRect.zero
    /// Why on-screen windows of the opening went to stills instead of the display picture, as the session line's
    /// counts (`off:1,overlap:2`); nil when none did.
    private var openingCropRejections: String?
    private var displayPicturePending = false
    /// Overview became visible while the zoom runs; others hear of it once the zoom has settled, so the work they do
    /// (surface updates) stays out of the transition.
    private var visibilityChangePending = false
    private var earlyPicture: EarlyPicture?
    /// Held-event and deferred-subscription totals when the running transition began.
    private var quietBaseline: (events: Int, subscriptions: Int) = (0, 0)
    private let profiler = OverviewMainThreadProfiler.shared
    /// Overview is taking keyboard input (from `takeKeyboardFocus` until the close begins), and from where.
    private var keyInputActive = false
    private var keyboardSource = OverviewKeyboardInputPolicy.Source.eventTap
    /// The app prewarmed Overview, so it wants the keyboard tap; made then, or after a later close if that failed.
    private var keyTapWanted = false
    /// The fingers or the close are carrying the zoom back towards the windows.
    private(set) var isZoomingBack = false {
        didSet { recorder.transitionChanged(active: state.isAnimating, closing: isZoomingBack || state.isClosing) }
    }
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
        recorder = OverviewSessionRecorder(watchdog: .shared)
        recorder.onFrame = { OverviewCaptureDelivery.drainArrived() }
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
        thumbnailCapture.onStreamStarted = { [weak self] in
            guard let self else { return }
            recorder.streamStarted(duringTransition: state.isAnimating || animator?.isTracking == true)
        }
    }

    isolated deinit {
        endOwnedSession()
        cleanup()
        windowSession.closeWindows()
    }

    private func visibilityChanged() {
        if state.isAnimating, state.isOpen {
            visibilityChangePending = true
            return
        }
        visibilityChangePending = false
        profiler.measure(.surfaces) { onVisibilityChanged?() }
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

    /// Wider or narrower on the selected desktop tile; the windows are laid out again, then Overview follows.
    func stepDesktopTileWidth(wider: Bool, in workspaceId: WorkspaceDescriptor.ID) {
        guard wmController?.niriLayoutHandler.stepDesktopTileWidth(wider: wider, in: workspaceId) == true else { return }
        mutationSession.completeColumnMove(in: workspaceId)
    }

    /// The longest a keyboard open waits for the full-resolution stills before zooming anyway.
    static let stillsWaitLimit: Duration = .milliseconds(120)

    func open() {
        guard beginOpening() else { return }
        takeKeyboardFocus(at: .keyboardOpen)
        guard motionPolicy.animationsEnabled else { return }
        // The zoom starts at full size, so it waits (briefly) for the display picture rather than upscaling.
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
        guard case .closed = state, let wmController else { return false }
        let startedAt = CACurrentMediaTime()
        // Opening starts here (or at the touch-down before it): capture is allowed from now until it closes.
        OverviewScreenCaptureGate.arm(now: startedAt)
        // Timed from here, so the snapshot and panel work of the first frame are attributed too.
        if !profiler.isActive { profiler.begin() }
        openGeneration &+= 1
        isZoomingBack = false
        // The picture asked for when the fingers touched down serves the first frame when no window moved since;
        // otherwise the one-off display picture is requested first, so it is on its way while the snapshot and
        // panels are built. Nothing of the screen is captured while Overview is closed.
        let pictureMonitor = wmController.monitorForInteraction() ?? wmController.workspaceManager.monitors.first
        // Ready before the cards exist: the one asked for when the fingers touched down.
        var readyPicture: OverviewPreviewFrame??
        let pictureSkip: OverviewCropSkip?
        var pictureIncluded: Set<WindowToken> = []
        if let early = pictureMonitor.flatMap(adoptEarlyPicture(on:)) {
            pictureSkip = nil
            pictureIncluded = early.included
            displayPicturePending = true
            if early.arrived {
                readyPicture = .some(early.frame)
            } else {
                let generation = openGeneration
                early.onArrival = { [weak self] picture in self?.displayPictureArrived(picture, generation: generation) }
            }
        } else {
            let request = profiler.measure(.captureRequest) {
                pictureMonitor.map(requestDisplayPicture(on:)) ?? .skipped(.noCaptureTarget)
            }
            pictureSkip = request.skip
            if case let .requested(included) = request { pictureIncluded = included }
        }
        let pictureRequested = pictureSkip == nil

        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingPostCloseHandoffValidity = nil

        prepareOpenState()
        let stillRequests = profiler.measure(.sessionSetup) {
            planOpeningPictures(on: pictureMonitor, pictureRequested: pictureRequested, included: pictureIncluded)
        }
        profiler.measure(.panelBuild) {
            windowSession.createWindows(
                controller: self,
                monitors: wmController.workspaceManager.monitors,
                palette: presentation.renderPalette
            )
        }
        profiler.measure(.sessionSetup) { beginOwnedSession() }

        // The session begins before the state changes: the change starts the transition (and the stall watchdog), and
        // beginning it afterwards would clear what the first heavy frame had already sampled.
        beginMeasuredSession(startedAt: startedAt, on: pictureMonitor)
        if motionPolicy.animationsEnabled {
            state = .opening
        } else {
            state = .open
            animator?.settle(at: 1)
        }

        updateWindowDisplays()
        profiler.measure(.panelShow) { windowSession.showWindows() }
        recorder.displayCropRejections(openingCropRejections)
        if let pictureSkip {
            recorder.displayCropsSkipped(pictureSkip)
        } else if pendingDisplayCrops.isEmpty {
            recorder.displayCropsSkipped(.noEligibleWindow)
        } else {
            recorder.displayCrops(pendingDisplayCrops.count)
        }
        // The cards exist now: a picture already in hand goes in before the first frame is drawn.
        if let readyPicture { displayPictureArrived(readyPicture, generation: openGeneration) }
        takeStills(stillRequests, opening: true)
        return true
    }

    /// A one-off display picture asked for when three fingers touched down, before the swipe was recognised.
    @MainActor
    private final class EarlyPicture {
        let displayId: CGDirectDisplayID
        let requestedAt: CFTimeInterval
        /// The windows the picture holds.
        var included: Set<WindowToken> = []
        var frame: OverviewPreviewFrame?
        var arrived = false
        var onArrival: ((OverviewPreviewFrame?) -> Void)?

        init(displayId: CGDirectDisplayID, requestedAt: CFTimeInterval) {
            self.displayId = displayId
            self.requestedAt = requestedAt
        }
    }

    /// How long a picture asked for at touch-down can still serve an open, and the least time between two asks.
    static let earlyPictureLifetime: CFTimeInterval = 0.6

    /// Three fingers touched down where a swipe up would open Overview: the one-off display picture is asked for
    /// now, a recognition delay before the swipe commits. Nothing is asked while the strip moves, in Low Power Mode,
    /// or more than once per `earlyPictureLifetime`; a touch that turns into a strip scroll just lets it go.
    func prepareOpeningPicture() {
        guard case .closed = state, motionPolicy.animationsEnabled, let wmController,
              !ProcessInfo.processInfo.isLowPowerModeEnabled
        else { return }
        let now = CACurrentMediaTime()
        if let earlyPicture, now - earlyPicture.requestedAt < Self.earlyPictureLifetime { return }
        guard let monitor = wmController.monitorForInteraction() ?? wmController.workspaceManager.monitors.first
        else { return }
        // The kept panel goes in now, transparent and click-through, so the open that may follow only changes its
        // alpha instead of ordering a full-screen window in on its first frame.
        profiler.measure(.panelOrderIn) {
            windowSession.orderInTransparent(
                on: monitor,
                lifetime: .milliseconds(Int(Self.earlyPictureLifetime * 1000))
            )
        }
        guard wmController.layoutRefreshController.layoutState.displayLinksByDisplay[monitor.displayId] == nil
        else { return }
        let scale = NSScreen.screens.first { $0.displayId == monitor.displayId }?.backingScaleFactor ?? 2
        let early = EarlyPicture(displayId: monitor.displayId, requestedAt: now)
        // The earliest gesture event of an open: capture is allowed for a moment, and for good once it opens.
        OverviewScreenCaptureGate.arm(now: now)
        let shown = shownWindowTokens()
        let request = OverviewDisplayCapture.capture(
            displayId: monitor.displayId,
            pixelWidth: Int((monitor.frame.width * scale).rounded()),
            pixelHeight: Int((monitor.frame.height * scale).rounded()),
            including: shown
        ) { [weak early] picture in
            guard let early else { return }
            early.frame = picture
            early.arrived = true
            let waiting = early.onArrival
            early.onArrival = nil
            waiting?(picture)
        }
        let skip = request.skip
        if case let .requested(included) = request { early.included = included }
        earlyPicture = skip == nil ? early : nil
        // First touch-down since launch (or since the displays changed), or a window has appeared since the last
        // list: ScreenCaptureKit's display, app and window list is fetched now, off the main thread, so the open this
        // touch leads to can ask for its picture, and its stills find their windows without a query of their own
        // (one running when they start is awaited, not repeated).
        if skip == .noCaptureTarget || !PreviewCaptureCoordinator.shared.listsEveryWindow(shown) {
            OverviewDisplayCapture.prepareCaptureTarget()
        }
    }

    /// The managed windows the display picture includes: every one macOS has not hidden. Those off this display are
    /// simply not drawn in it.
    private func shownWindowTokens() -> [WindowToken] {
        guard let manager = wmController?.workspaceManager else { return [] }
        return manager.allEntries().map(\.token).filter { !manager.isWindowSuppressedByMacOS($0) }
    }

    /// The touch-down picture, when it is recent, of this display, and no window moved since it was asked for.
    private func adoptEarlyPicture(on monitor: Monitor) -> EarlyPicture? {
        guard let early = earlyPicture else { return nil }
        earlyPicture = nil
        guard motionPolicy.animationsEnabled, early.displayId == monitor.displayId,
              CACurrentMediaTime() - early.requestedAt < Self.earlyPictureLifetime,
              OverviewGeometryClock.lastChange <= early.requestedAt
        else { return nil }
        return early
    }

    private func beginMeasuredSession(startedAt: CFTimeInterval, on pictureMonitor: Monitor?) {
        let monitor = pictureMonitor
            ?? projection.activeInteractionMonitorId.flatMap { wmController?.workspaceManager.monitor(byId: $0) }
            ?? wmController?.workspaceManager.monitors.first
        let screen = NSScreen.screens.first { $0.displayId == monitor?.displayId }
        let scale = screen?.backingScaleFactor ?? 2
        let size = monitor.map { CGSize(width: $0.frame.width * scale, height: $0.frame.height * scale) } ?? .zero
        recorder.begin(
            windowCount: overviewSnapshot.windows.count,
            displaySize: size,
            refreshRate: screen?.maximumFramesPerSecond ?? 60,
            at: startedAt
        )
        updateFrameClock()
    }

    /// Asks for one picture of the display at its native pixel size, and returns why not when it cannot. It is
    /// skipped while the strip is moving, since the windows would not be where their frames say by the time it is
    /// taken.
    private func requestDisplayPicture(on monitor: Monitor) -> OverviewDisplayCapture.Request {
        displayPicturePending = false
        guard let wmController else { return .skipped(.noCaptureTarget) }
        guard motionPolicy.animationsEnabled else { return .skipped(.animationsOff) }
        guard wmController.layoutRefreshController.layoutState.displayLinksByDisplay[monitor.displayId] == nil else {
            return .skipped(.stripMoving)
        }
        let scale = NSScreen.screens.first { $0.displayId == monitor.displayId }?.backingScaleFactor ?? 2
        let generation = openGeneration
        let request = OverviewDisplayCapture.capture(
            displayId: monitor.displayId,
            pixelWidth: Int((monitor.frame.width * scale).rounded()),
            pixelHeight: Int((monitor.frame.height * scale).rounded()),
            including: shownWindowTokens()
        ) { [weak self] picture in
            self?.displayPictureArrived(picture, generation: generation)
        }
        displayPicturePending = request.skip == nil
        return request
    }

    /// Decides where each displayed window's opening picture comes from. Windows fully on screen with nothing in
    /// front of them wait for the display picture, and any older picture of them is dropped so the window itself
    /// shows until it lands; the rest of the on-screen windows get full-size stills now, asked for first; parked
    /// windows keep the picture they have, or get a drawn-size still when they have none. Returns the stills to take.
    /// Why on-screen windows went to stills is kept for the session's line (`openingCropRejections`), and the most
    /// telling one is logged (`overview_crop_reject`).
    private func planOpeningPictures(
        on pictureMonitor: Monitor?,
        pictureRequested: Bool,
        included: Set<WindowToken>
    ) -> [OverviewPreviewRequest] {
        pendingDisplayCrops = []
        openingCropRejections = nil
        guard let wmController else { return [] }
        var onScreenRequests: [OverviewPreviewRequest] = []
        var parkedRequests: [OverviewPreviewRequest] = []
        // The window server's front-to-back order: which included window lies over which in the picture.
        let frontToBack = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]])
            .map { OverviewDisplayCrop.frontToBack(from: $0) } ?? []
        var rejected: [(appName: String, frame: CGRect, rejection: OverviewDisplayCrop.Rejection)] = []
        for monitor in wmController.workspaceManager.monitors {
            guard let layout = projection.layoutsByMonitor[monitor.id] else { continue }
            let viewport = OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
            let scale = NSScreen.screens.first { $0.displayId == monitor.displayId }?.backingScaleFactor ?? 2
            // An inactive tab is not drawn as a card: it is never cut itself, and covers its shown tab only if the
            // window server puts it in front (it is in the picture like every shown window).
            let drawn = Set(layout.allWindows.filter(\.isDisplayed).map(\.handle))
            let known = overviewSnapshot.windows.sorted { $0.value.token.windowId < $1.value.token.windowId }
            let verdicts = OverviewDisplayCrop.verdicts(
                for: known.map {
                    OverviewDisplayCrop.Window(
                        frame: $0.value.frame,
                        isNativeFullscreen: $0.value.isNativeFullscreen,
                        isDrawn: drawn.contains($0.key),
                        windowId: UInt32(truncatingIfNeeded: $0.value.token.windowId),
                        isIncluded: included.contains($0.value.token),
                        appName: $0.value.appName
                    )
                },
                displayFrame: monitor.frame,
                frontToBack: frontToBack
            )
            var verdictByHandle: [WindowHandle: OverviewDisplayCrop.Verdict] = [:]
            for (index, entry) in known.enumerated() { verdictByHandle[entry.key] = verdicts[index] }
            let usesPicture = pictureRequested && monitor.id == pictureMonitor?.id
            for window in layout.allWindows where window.isDisplayed {
                let verdict = verdictByHandle[window.handle] ?? .offDisplay
                let frame = overviewSnapshot.windows[window.handle]?.frame
                if verdict == .displayPicture, usesPicture, let frame {
                    pendingDisplayCrops.append((window.handle, frame))
                    thumbnailCapture.dropPreview(for: window.handle)
                    continue
                }
                if usesPicture, let rejection = verdict.rejection, let frame {
                    rejected.append((overviewSnapshot.windows[window.handle]?.appName ?? "", frame, rejection))
                }
                if verdict == .offDisplay {
                    if thumbnailCapture.preview(for: window.handle) != nil { continue }
                    parkedRequests.append(stillRequest(for: window, viewport: viewport, scale: scale))
                } else {
                    onScreenRequests.append(stillRequest(for: window, viewport: viewport, scale: scale))
                }
            }
            if usesPicture { pendingDisplayFrame = monitor.frame }
        }
        openingCropRejections = OverviewDisplayCrop.reasonCounts(rejected.map(\.rejection))
        if let explained = OverviewDisplayCrop.explained(rejected) {
            Log.overview.notice(OverviewDisplayCrop.rejectLine(
                appName: explained.appName, frame: explained.frame, rejection: explained.rejection
            ))
        }
        if pendingDisplayCrops.isEmpty { displayPicturePending = false }
        // The windows the zoom starts on are asked for first; parked ones are small and wanted only later.
        let requests = onScreenRequests + parkedRequests
        stillsPending = displayPicturePending || !requests.isEmpty
        return requests
    }

    private func stillRequest(for window: OverviewWindowItem, viewport: CGRect, scale: CGFloat) -> OverviewPreviewRequest {
        let drawn = OverviewThumbnailSizing.drawnSize(for: window, viewportFrame: viewport, transitioning: true)
        let windowSize = window.originalFrame.size.hasFinitePositiveDimensions() ? window.originalFrame.size : drawn
        let pixels = OverviewCapturePolicy.requestedPixels(drawnSize: drawn, backingScale: scale, windowSize: windowSize)
        return OverviewPreviewRequest(handle: window.handle, pixelWidth: pixels.width, pixelHeight: pixels.height)
    }

    /// Cuts every waiting window's rectangle out of the display picture. If no picture came, those windows fall
    /// back to stills of their own.
    private func displayPictureArrived(_ picture: OverviewPreviewFrame?, generation: UInt64) {
        guard generation == openGeneration, displayPicturePending else { return }
        profiler.measure(.displayCrop) { cutDisplayPicture(picture) }
    }

    private func cutDisplayPicture(_ picture: OverviewPreviewFrame?) {
        displayPicturePending = false
        let crops = pendingDisplayCrops
        pendingDisplayCrops = []
        guard state.isOpen else {
            recorder.displayCropsSkipped(.closedEarly)
            return
        }
        guard let picture else {
            recorder.displayCropsSkipped(.captureFailed)
            fallBackToStills(for: crops.map(\.handle))
            return
        }
        var delivered = 0
        for (handle, frame) in crops where overviewSnapshot.windows[handle] != nil {
            guard let rect = OverviewDisplayCrop.contentsRect(
                windowFrame: frame,
                displayFrame: pendingDisplayFrame,
                pictureWidth: picture.surface.width,
                pictureHeight: picture.surface.height
            ) else { continue }
            thumbnailCapture.offerStill(OverviewPreviewFrame(cropping: picture, to: rect), for: handle)
            delivered += 1
        }
        recorder.displayCrops(delivered)
        if delivered > 0 { recorder.sharpContentAvailable() }
        finishWaitingForStills()
    }

    private func fallBackToStills(for handles: [WindowHandle]) {
        guard let wmController else { return }
        var requests: [OverviewPreviewRequest] = []
        for monitor in wmController.workspaceManager.monitors {
            guard let layout = projection.layoutsByMonitor[monitor.id] else { continue }
            let viewport = OverviewLayoutCalculator.viewportFrame(for: monitor.frame)
            let scale = NSScreen.screens.first { $0.displayId == monitor.displayId }?.backingScaleFactor ?? 2
            for handle in handles {
                guard let window = layout.window(for: handle) else { continue }
                requests.append(stillRequest(for: window, viewport: viewport, scale: scale))
            }
        }
        takeStills(requests, opening: true)
    }

    /// Takes one-off stills. On open they count towards the session's first sharp picture and its stills time.
    private func takeStills(_ requests: [OverviewPreviewRequest], opening: Bool) {
        guard !requests.isEmpty else {
            if opening, !displayPicturePending { finishWaitingForStills() }
            return
        }
        let generation = openGeneration
        stills.capture(
            requests,
            deliver: { [weak self] handle, frame in
                guard let self, generation == openGeneration, state.isOpen,
                      overviewSnapshot.windows[handle] != nil else { return }
                profiler.measure(.stillDelivery) {
                    thumbnailCapture.offerStill(frame, for: handle)
                    if opening, isOnScreen(handle) { recorder.sharpContentAvailable() }
                }
            },
            completion: { [weak self] milliseconds in
                guard let self, opening, generation == openGeneration else { return }
                recorder.stills(milliseconds: milliseconds)
                if !displayPicturePending { finishWaitingForStills() }
            }
        )
    }

    private func finishWaitingForStills() {
        stillsPending = false
        let ready = onStillsReady
        onStillsReady = nil
        ready?()
    }

    private func isOnScreen(_ handle: WindowHandle) -> Bool {
        guard let wmController, let frame = overviewSnapshot.windows[handle]?.frame else { return false }
        return wmController.workspaceManager.monitors.contains {
            OverviewDisplayCrop.isOnDisplay(frame, displayFrame: $0.frame)
        }
    }

    func endZoomBack() {
        isZoomingBack = false
    }

    /// The zoom back lands on the windows at full size. Streams already running grow to that size in place (see
    /// `updatePreviewVisibility`); only landing windows with neither a running stream nor a picture that size (the
    /// display crop, when the zoom is reversed before it settled) get a still, so the close waits on nothing.
    func prepareZoomBack() {
        isZoomingBack = true
        updatePreviewVisibility()
        let missing = profiler.measure(.closePrepare) {
            closeRequests().filter {
                !thumbnailCapture.hasRunningSource(for: $0.handle) && thumbnailCapture.preview(satisfying: $0) == nil
            }
        }
        takeStills(missing, opening: false)
    }

    /// The frame clock runs for the whole open and close transition, finger-tracked or animated, and only then.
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
        isZoomingBack = false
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
        profiler.measure(.snapshot) { overviewSnapshot.build() }

        let manager = wmController.workspaceManager
        let focusedHandle = manager.selectedManagedToken.flatMap { manager.handle(for: $0) }
            .flatMap { overviewSnapshot.windows[$0] != nil ? $0 : nil }
        if let selection = OverviewSelection.opening(
            selectedDesktopTile: wmController.niriLayoutHandler.selectedDesktopTileWorkspaceId(),
            focusedWindow: focusedHandle
        ) {
            projection.selection = selection
        }

        profiler.measure(.layoutSolve) { projection.rebuildProjectedLayouts() }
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

        let resolvedTargetWindow = reason == .selection ? targetWindow : nil
        if reason == .selection {
            pickOnStrip(resolvedTargetWindow.map(OverviewSelection.window) ?? projection.selection)
        }
        if let resolvedTargetWindow {
            prepareActivation(resolvedTargetWindow)
        }
        focusSession.pendingDismissReason = reason
        focusSession.pendingFocusTargetWindow = resolvedTargetWindow
        focusSession.pendingPostCloseHandoffValidity = focusSession.currentPostCloseHandoffValidity()

        projection.settleRestFrames(targetWindow: resolvedTargetWindow)
        state = .closing(targetWindow: resolvedTargetWindow)
        updateWindowDisplays()
        if animated, motionPolicy.animationsEnabled { prepareZoomBack() }

        if animated && motionPolicy.animationsEnabled {
            animator?.startCloseAnimation(
                targetWindow: resolvedTargetWindow,
                displayIds: windowSession.displayIds
            )
        } else {
            completeCloseTransition(targetWindow: resolvedTargetWindow)
        }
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

        overviewSnapshot.refresh(affectedWorkspaceIds: affectedWorkspaceIds, settledNiriFrames: settledNiriFrames)

        if let selectedHandle,
           overviewSnapshot.windows[selectedHandle] != nil,
           workspaceManager.entry(for: selectedHandle) != nil
        {
            projection.selectedWindowHandle = selectedHandle
        }
        projection.rebuildProjectedLayouts(
            preservingSelectedAnchors: anchors,
            revealingSelection: revealingSelection && !preservesViewport
        )
        windowSession.updateWindowDisplays(state: state, update: update)
    }

    private func updateWindowDisplays(palette: OverviewRenderPalette? = nil) {
        windowSession.updateWindowDisplays(state: state, palette: palette)
    }

    private func updatePreviewVisibility() {
        profiler.measure(.streamReconcile) { reconcilePreviews() }
    }

    private func reconcilePreviews() {
        let represented = Set(overviewSnapshot.windows.keys)
        let transitioning = state.isAnimating || animator?.isTracking == true
        switch state {
        case .closed:
            return
        case .closing:
            break
        case .opening,
             .open:
            guard isZoomingBack else { break }
        }
        thumbnailCapture.holdsSharperPictures = transitioning
        // No stream starts while the zoom runs; queued ones start, most relevant first, once it has settled.
        thumbnailCapture.startsDeferred = transitioning
        guard !windowSession.displayIds.isEmpty else {
            thumbnailCapture.reconcile(represented: represented, visible: [])
            return
        }
        if state.isClosing || isZoomingBack {
            thumbnailCapture.reconcile(represented: represented, visible: closeRequests())
            return
        }
        let requests = OverviewThumbnailSizing.captureRequests(projections: previewProjections(transitioning: transitioning))
        thumbnailCapture.reconcile(represented: represented, visible: requests, prioritizing: selectedWindowHandle)
    }

    private func closeRequests() -> [OverviewPreviewRequest] {
        OverviewThumbnailSizing.closeRequests(projections: previewProjections(transitioning: true))
    }

    private func previewProjections(transitioning: Bool) -> [OverviewPreviewProjection] {
        guard let wmController else { return [] }
        let screens = NSScreen.screens
        var hot: Set<WindowHandle> = []
        if let hovered = windowSession.hoveredHandle { hot.insert(hovered) }
        if let dragged = drag.draggedHandle { hot.insert(dragged) }
        if let selected = selectedWindowHandle { hot.insert(selected) }
        let underPressure = thumbnailCapture.coordinator.isUnderMemoryPressure
        return wmController.workspaceManager.monitors.compactMap { monitor in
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
    }

    func onAnimationComplete(state: OverviewState) {
        if case .open = state { isZoomingBack = false }
        self.state = state
        updateWindowDisplays()
    }

    func completeCloseTransition(targetWindow: WindowHandle?) {
        guard state.isOpen else { return }
        let rememberedZoom = Double(projection.scale)
        focusSession.completeCloseTransition(targetWindow: targetWindow) {
            // The panel leaves the screen: a touch-down picture from while it was up is no use.
            OverviewGeometryClock.noteChange()
            animator?.settle(at: 0)
            stills.cancel()
            stillsPending = false
            onStillsReady = nil
            displayPicturePending = false
            pendingDisplayCrops = []
            isZoomingBack = false
            state = .closed
            recorder.end()
            wmController?.overviewZoom = rememberedZoom
            cleanup()
            endOwnedSession()
            updateWindowDisplays()
            logCaptureLeaks()
            // Accessibility may have been granted since the prewarm: the tap is made outside any transition.
            if keyTapWanted, !OverviewKeyTap.shared.isInstalled { OverviewKeyTap.shared.install() }
            onSessionEnded?()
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
            onApplicationActivated: { [weak self] pid in self?.handleApplicationActivated(pid) },
            onDisplayChange: { [weak self] in self?.completeCloseTransition(targetWindow: nil) }
        )
        focusSession.pendingDismissReason = .cancel
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
    }

    /// Overview takes keyboard input, at the moments `OverviewKeyboardFocusPolicy` names. Keys come from the keyboard
    /// event tap; the panel does not become key, so nothing runs AppKit's key-window work (its cursor update queries
    /// the window server synchronously). Without the tap, or with Secure Event Input on, the panel becomes key instead,
    /// once the zoom has settled (`OverviewKeyboardInputPolicy`).
    func takeKeyboardFocus(at moment: OverviewKeyboardFocusPolicy.Moment) {
        guard OverviewKeyboardFocusPolicy.takesKeyboardInput(at: moment) else { return }
        environment.willTakeKeyboardFocus()
        guard !keyInputActive else {
            makePanelKeyIfNeeded()
            return
        }
        keyInputActive = true
        let routing = OverviewKeyRouting.open(modifier: wmController?.hotkeys.modifier ?? .default)
        let tapLive = environment.startKeyRouting(
            routing,
            { [weak self] press in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.receiveTappedKey(press) }
                }
            },
            { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.fallBackToKeyPanel() }
                }
            }
        )
        keyboardSource = OverviewKeyboardInputPolicy.source(
            tapLive: tapLive,
            secureInputActive: wmController?.secureInputMonitor.isSecureInputActive ?? false
        )
        makePanelKeyIfNeeded()
    }

    private func receiveTappedKey(_ press: OverviewKeyPress) {
        guard keyInputActive else { return }
        profiler.measure(.overviewInput) { _ = input.handleKeyPress(press) }
    }

    /// The tap stopped seeing keys (Secure Event Input came on, or the system disabled it): the panel takes them.
    func fallBackToKeyPanel() {
        guard keyInputActive, keyboardSource != .keyPanel else { return }
        keyboardSource = .keyPanel
        makePanelKeyIfNeeded()
    }

    /// Secure Event Input changed while Overview may be up. Turning on means the tap sees no keys any more.
    func secureInputChanged(_ active: Bool) {
        if active { fallBackToKeyPanel() }
    }

    /// In the fallback, the panel becomes key on the next turn of the run loop once the zoom has settled.
    private func makePanelKeyIfNeeded() {
        guard keyInputActive, keyboardSource == .keyPanel else { return }
        let generation = openGeneration
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.openGeneration, self.keyInputActive else { return }
                var settled = self.animator?.isTracking != true && self.animator?.isAnimating != true
                if case .open = self.state {} else { settled = false }
                guard OverviewKeyboardInputPolicy.makesPanelKey(source: self.keyboardSource, zoomSettled: settled)
                else { return }
                self.profiler.measure(.panelKey) { self.windowSession.primaryOverviewWindow()?.makeKeyWithoutActivating() }
            }
        }
    }

    private func stopKeyInput() {
        guard keyInputActive else { return }
        keyInputActive = false
        keyboardSource = .eventTap
        environment.stopKeyRouting()
    }

    /// While the open or close transition runs, the event intake and the window-server subscription hold their
    /// non-urgent work (`WMController.beginTransitionQuietPeriod`).
    private func updateTransitionQuietPeriod() {
        guard let wmController else { return }
        if state.isAnimating {
            quietBaseline = (wmController.eventIntake.quietPeriodHeldTotal,
                             wmController.axEventHandler.windowSubscriptionGate.deferredDuringTransitions)
            wmController.beginTransitionQuietPeriod()
        } else {
            wmController.endTransitionQuietPeriod()
            recorder.heldDuringTransitions(
                events: wmController.eventIntake.quietPeriodHeldTotal - quietBaseline.events,
                subscriptions: wmController.axEventHandler.windowSubscriptionGate.deferredDuringTransitions
                    - quietBaseline.subscriptions
            )
        }
    }


    /// Another app became active (Command-Tab, a click outside Overview, a Dock click): Overview closes.
    func handleApplicationActivated(_ pid: pid_t?) {
        guard OverviewKeyboardInputPolicy.dismissesOnActivation(
            activatedPID: pid,
            ownPID: environment.currentProcessID(),
            overviewOpen: state.isOpen,
            closing: state.isClosing
        ) else { return }
        dismiss(reason: .externalDeactivation, animated: true)
    }

    /// Overview has closed: every capture must be gone. Logs what is still alive (all zero expected).
    private func logCaptureLeaks() {
        let coordinator = thumbnailCapture.coordinator
        coordinator.cancelScheduledRefresh()
        let streams = OverviewScreenCaptureGate.liveStreamCount
        let queries = coordinator.pendingCaptureListQueries
        let line = OverviewScreenCaptureGate.leakLine(streams: streams, captureListQueries: queries)
        if streams > 0 || queries > 0 {
            Log.overview.error(line)
        } else {
            Log.overview.notice(line)
        }
    }

    private func cleanup() {
        thumbnailCapture.clear()
        input.reset()
        projection.searchQuery = ""
        projection.scale = 1.0
        projection.selectedWindowHandle = nil
        projection.activeInteractionMonitorId = nil
        overviewSnapshot.reset()
        projection.resetLayouts()
        drag.reset()
        mutationSession.reset()
        windowSession.hideWindows()
    }

    /// Builds the panels and spare cards once, shortly after launch, so the first open builds nothing.
    func prewarm() {
        guard case .closed = state, let wmController else { return }
        windowSession.prewarm(
            controller: self,
            monitors: wmController.workspaceManager.monitors,
            palette: presentation.renderPalette
        )
        // The measuring display link is made now, paused, so the first open only unpauses it.
        let displayId = (wmController.monitorForInteraction() ?? wmController.workspaceManager.monitors.first)?.displayId
        recorder.prepareFrameClock(on: NSScreen.screens.first { $0.displayId == displayId } ?? NSScreen.main)
        keyTapWanted = true
        OverviewKeyTap.shared.install()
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
