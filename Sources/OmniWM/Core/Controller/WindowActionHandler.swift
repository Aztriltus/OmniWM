// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
final class WindowActionHandler {
    enum AppUnhideRequestResult {
        case applicationUnavailable
        case requestReportedSent
        case requestReportedNotSent
    }

    weak var controller: WMController?
    private let floatingWindows: FloatingWindowRaiser
    private let appReveal: AppRevealActions
    private let unminimizeWindow: (AXWindowRef) -> Bool

    @ObservationIgnored
    private var overviewControllerStorage: OverviewController?
    private var overviewController: OverviewController {
        if let overviewControllerStorage {
            return overviewControllerStorage
        }
        guard let controller else { fatal("WindowActionHandler requires controller") }
        let oc = OverviewController(wmController: controller, motionPolicy: controller.motionPolicy)
        oc.onVisibilityChanged = { [weak self] in
            self?.controller?.niriEdgePictures.reconcileLiveStreams()
            self?.controller?.surfaceReconciler.noteWorldChanged()
        }
        oc.onPrepareActivation = { [weak self] handle, workspaceId in
            self?.prepareOverviewSelection(handle: handle, workspaceId: workspaceId)
        }
        oc.onActivateWindow = { [weak self] handle, workspaceId in
            self?.activateWindowFromOverview(handle: handle, workspaceId: workspaceId)
        }
        oc.onActivateWorkspace = { _ in true }
        oc.onSessionEnded = { [weak self] in self?.updateOverviewWarmCapture() }
        oc.onCloseWindow = { [weak self] handle in
            self?.closeWindow(handle: handle) ?? false
        }
        overviewControllerStorage = oc
        return oc
    }

    init(
        controller: WMController,
        visibleOwnedWindowsProvider: @escaping () -> [NSWindow] = {
            OwnedWindowRegistry.shared.visibleWindows(kind: .utility)
        },
        frontOwnedWindow: @escaping (NSWindow) -> Void = { window in
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        },
        requestApplicationUnhide: @escaping (pid_t) -> AppUnhideRequestResult = { pid in
            guard let app = NSRunningApplication(processIdentifier: pid),
                  !app.isTerminated
            else {
                return .applicationUnavailable
            }
            return app.unhide() ? .requestReportedSent : .requestReportedNotSent
        },
        unminimizeWindow: @escaping (AXWindowRef) -> Bool = AXWindowService.unminimize
    ) {
        self.controller = controller
        self.unminimizeWindow = unminimizeWindow
        floatingWindows = FloatingWindowRaiser(
            controller: controller,
            visibleOwnedWindowsProvider: visibleOwnedWindowsProvider,
            frontOwnedWindow: frontOwnedWindow
        )
        appReveal = AppRevealActions(controller: controller, requestApplicationUnhide: requestApplicationUnhide)
    }

    @discardableResult
    func raiseAllFloatingWindows() -> ExternalCommandResult {
        floatingWindows.raiseAllFloatingWindows()
    }

    func toggleFloatingFocus() -> ExternalCommandResult {
        floatingWindows.toggleFloatingFocus()
    }

    @discardableResult
    func completeAppRevealFocus(intentId: IntentID) -> Bool {
        appReveal.completeAppRevealFocus(intentId: intentId)
    }

    func toggleOverview() {
        guard FixedSettings.overviewEnabled == true else { return }
        overviewController.toggle()
    }

    /// Delay after services start before Overview's panels and cards are built, off the critical path.
    static let overviewPrewarmDelay: Duration = .seconds(3)

    /// Builds Overview's panels and spare cards once, shortly after launch, so the first open builds nothing.
    func scheduleOverviewPrewarm() {
        guard FixedSettings.overviewEnabled else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.overviewPrewarmDelay)
            guard let self, controller?.isEnabled == true else { return }
            overviewController.prewarm()
        }
    }

    /// Keeps the low-rate display picture running on the screen Overview opens on, while tiling is on.
    func updateOverviewWarmCapture() {
        guard let controller else { return }
        let wanted = FixedSettings.overviewEnabled && controller.isEnabled && controller.hasStartedServices
            && controller.motionPolicy.animationsEnabled
        let monitor = controller.monitorForInteraction() ?? controller.workspaceManager.monitors.first
        let scale = NSScreen.screens.first { $0.displayId == monitor?.displayId }?.backingScaleFactor ?? 2
        let size = monitor.map {
            (width: Int(($0.frame.width * scale).rounded()), height: Int(($0.frame.height * scale).rounded()))
        } ?? (width: 0, height: 0)
        OverviewWarmDisplayCapture.shared.update(wanted: wanted, displayId: monitor?.displayId, pixelSize: size)
    }

    func openOverview() {
        guard FixedSettings.overviewEnabled == true else { return }
        overviewController.open()
    }

    func dismissOverview() {
        overviewControllerStorage?.input.dismissToSelection(animated: true)
    }

    var overviewState: OverviewState {
        overviewControllerStorage?.state ?? .closed
    }

    var isOverviewGestureActive: Bool {
        overviewControllerStorage?.isInteractiveTransitionActive == true
    }

    var overviewTransitionProgress: Double {
        overviewControllerStorage?.transitionProgress ?? 0
    }

    func prepareOverviewGesture() {
        guard FixedSettings.overviewEnabled else { return }
        overviewController.prepareOpeningPicture()
    }

    func beginOverviewGesture() -> Bool {
        guard FixedSettings.overviewEnabled == true else { return false }
        return overviewController.beginInteractiveTransition()
    }

    func updateOverviewGesture(
        cumulativeUnits: Double, timestamp: TimeInterval, recognitionMovement: SwipeEvent? = nil
    ) {
        overviewControllerStorage?.updateInteractiveTransition(
            cumulativeUnits: cumulativeUnits, timestamp: timestamp, recognitionMovement: recognitionMovement
        )
    }

    func endOverviewGesture(timestamp: TimeInterval?) {
        overviewControllerStorage?.endInteractiveTransition(timestamp: timestamp)
    }

    func handleOverviewHotkey(_ invocation: HotkeyInvocation) -> OverviewHotkeyDisposition {
        overviewControllerStorage?.input.handleHotkeyInvocation(invocation) ?? .inactive
    }

    func updateOverviewSettings() {
        overviewControllerStorage?.updateSettings()
    }


    func invalidateOverviewDeferredActionsForServiceStop() {
        overviewControllerStorage?.invalidateDeferredActionsForServiceStop()
    }

    func handleOverviewWindowRemoved(_ entry: WindowState) {
        overviewControllerStorage?.handleManagedWindowRemoved(entry)
    }

    func refreshOverviewProjection(
        affectedWorkspaceIds: Set<WorkspaceDescriptor.ID>,
        selectedToken: WindowToken? = nil
    ) {
        let selectedHandle = selectedToken.flatMap { controller?.workspaceManager.handle(for: $0) }
        overviewControllerStorage?.refreshCachedOverviewProjection(
            affectedWorkspaceIds: affectedWorkspaceIds,
            selectedHandle: selectedHandle
        )
    }

    func isOverviewOpen() -> Bool {
        overviewState.isOpen
    }

    private func activateWindowFromOverview(handle: WindowHandle, workspaceId: WorkspaceDescriptor.ID) {
        guard let controller else { return }
        guard let entry = controller.workspaceManager.entry(for: handle) else { return }
        if entry.layoutReason == .nativeFullscreen {
            guard let record = controller.workspaceManager.nativeFullscreenRecord(for: entry.token) else { return }
            controller.activateNativeFullscreenPlaceholder(record.originalToken)
            return
        }
        navigateToWindowInternal(
            token: handle.id, workspaceId: workspaceId, affectedWorkspaces: [workspaceId]
        )
    }

    func closeWindow(handle: WindowHandle) -> Bool {
        guard let controller else { return false }
        guard let entry = controller.workspaceManager.entry(for: handle) else { return false }

        guard let axRef = entry.axRef else { return false }
        let element = axRef.element
        return MainThreadAXSpanTrace.measure(.closeButtonPress, pid: entry.pid, windowId: entry.windowId) {
            var closeButton: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &closeButton) == .success,
               let closeButton = AXUIElement.from(closeButton)
            {
                return performAXAction(
                    closeButton,
                    kAXPressAction as CFString,
                    noteKey: "performPressFailed"
                ) == .success
            }
            return false
        } succeeded: { $0 }
    }

    @discardableResult
    func navigateToExplicitlySelectedWindow(
        handle: WindowHandle,
        focusOrigin: ManagedFocusOrigin = .keyboardOrProgrammatic
    ) -> Bool {
        appReveal.requestIfNeeded(handle: handle, destination: .window, focusOrigin: focusOrigin)
    }

    @discardableResult
    func focusManagedWindow(token: WindowToken) -> Bool {
        guard let controller else { return false }
        guard let handle = controller.workspaceManager.handle(for: token) else { return false }
        return focusManagedWindow(handle: handle)
    }

    @discardableResult
    func focusManagedWindow(
        handle: WindowHandle,
        focusOrigin: ManagedFocusOrigin = .keyboardOrProgrammatic
    ) -> Bool {
        guard restoreMinimizedWindowIfNeeded(handle) else { return false }
        let navigated = navigateToExplicitlySelectedWindow(handle: handle, focusOrigin: focusOrigin)
        if navigated,
           let controller,
           let originalToken = AppRevealActions.suspendedNativeFullscreenOriginalToken(
               for: handle.id,
               controller: controller
           )
        {
            controller.activateNativeFullscreenPlaceholder(originalToken)
        }
        return navigated
    }
}

extension WindowActionHandler {
    func runningAppsWithWindows() -> [RunningAppInfo] {
        guard let controller else { return [] }
        let windows = controller.workspaceManager.windowQueries
        var groups = TrackedAppGroups()
        var icons: [WindowToken: NSImage] = [:]
        groups.collect(windows: windows, cache: controller.appInfoCache) { token, icon in
            icons[token] = icon
        }
        return groups.order.map { index in
            let app = groups.apps[index]
            let frame = windows.entry(for: app.token)?.axRef.flatMap(AXWindowService.framePreferFast)
                ?? .zero
            return RunningAppInfo(
                id: TrackedAppGroups.key(bundleId: app.bundleId, pid: app.token.pid),
                pid: app.token.pid,
                bundleId: app.bundleId,
                appName: app.displayName,
                icon: icons[app.token],
                windowSize: frame.size
            )
        }
    }

    private func restoreMinimizedWindowIfNeeded(_ handle: WindowHandle) -> Bool {
        guard let controller,
              let entry = controller.workspaceManager.entry(for: handle)
        else { return true }
        guard entry.observedState.isMinimized, let axRef = entry.axRef else { return true }
        guard unminimizeWindow(axRef) else { return false }
        controller.axEventHandler.updateWindowMinimizedState(false, token: entry.token)
        return true
    }
}
