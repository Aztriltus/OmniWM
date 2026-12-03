// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func configureInputRouting() {
        presentationShortcutCache.layoutObserver.observe { [weak self] in
            self?.presentationShortcutLayoutDidChange(KeyboardLayoutKeyCode.charactersByKeyCode())
        }
        axManager.isWindowParked = { [workspaceManager] windowId in
            workspaceManager.withEntry(forWindowId: windowId) { $0.hiddenState != nil } == true
        }
        axManager.onParkFrameApplyFailed = { [weak self] result in
            self?.layoutRefreshController.repairLayoutTransientPark(after: result)
        }
        intentLedger.seqProvider = { [eventIntake] in eventIntake.lastSeq }
        intentLedger.deadlineWheel = deadlineWheel
        focusPolicyEngine.intentLedger = intentLedger
        focusPolicyEngine.deadlineWheel = deadlineWheel
        hotkeys.onCommand = { [weak self] invocation in
            guard let self else { return }
            if !eventIntake.enqueue(.hotkeyInvocation(invocation)) {
                _ = CommandHandler.handleHotkeyInvocation(invocation, controller: self)
            }
        }
    }

    func configureSurfaceCallbacks() {
        settings.focus.onParkingEdgeSettingsChange = { [weak self] in
            self?.surfaceReconciler.noteWorldChanged()
        }
        secureInputIndicator.openHotkeysSettings = { [weak self] in
            self?.statusBarController?.openSettings(section: .hotkeys)
        }
        secureInputIndicator.showsExplanationAutomatically = settings.showSecureInputExplanation
        settings.onShowSecureInputExplanationChanged = { [weak self] enabled in
            self?.secureInputIndicator.showsExplanationAutomatically = enabled
        }
        tabRailManager.onDrag = { [weak self] drag in
            self?.mouseEventHandler.handleTabRailDrag(drag)
        }
        tabRailManager.acceptsDrags = { _ in true }
        tabRailManager.onSelect = { [weak self] info, visualIndex, token in
            guard let self else { return }
            switch info.owner {
            case .niriColumn:
                layoutRefreshController.selectTabInNiri(
                    info: info,
                    visualIndex: visualIndex,
                    expectedToken: token
                )
            }
        }
    }

    func configureWorldCallbacks() {
        workspaceManager.onSessionStateChanged = { [weak self] surfaceScope in
            self?.handleSessionStateChanged(surfaceScope: surfaceScope)
        }
        workspaceManager.onRuntimeInvalidation = { [weak self] workspaceId, domains, surfaceScope in
            self?.handleRuntimeInvalidation(
                workspaceId: workspaceId,
                domains: domains,
                surfaceScope: surfaceScope
            )
        }
        workspaceManager.onWindowPresenceObserved = { [weak self] handle in
            self?.layoutRefreshController.recordWindowPresence(handle)
            self?.axEventHandler.probeUnresolvedNativeFocus(after: handle.token)
        }
        workspaceManager.onWindowRemoved = { [weak self] entry in
            self?.windowActionHandlerStorage?.handleOverviewWindowRemoved(entry)
            self?.niriEdgePictures.remove(entry.token)
            PreviewCaptureCoordinator.shared.windowRemoved(entry.token)
        }
        workspaceManager.onDeferredWorkspaceMonitorMove = { [weak self] outcome in
            self?.layoutRefreshController.commitWorkspaceMonitorTransition(outcome)
        }
        workspaceManager.onAnimationMotionsWillBeRemoved = { [weak self] workspaceIds in
            guard let self else { return }
            for workspaceId in workspaceIds {
                self.niriLayoutHandler.terminateViewportGesture(
                    for: workspaceId,
                    disposition: .settleLiveOffset
                )
                let displayIds = self.niriLayoutHandler.scrollAnimationByDisplay.compactMap { displayId, registered in
                    registered == workspaceId ? displayId : nil
                }
                for displayId in displayIds {
                    self.layoutRefreshController.stopScrollAnimation(for: displayId)
                }
            }
        }
    }

    func configureFocusAndMenuCallbacks() {
        focusPolicyEngine.onLeaseChanged = { [weak self] lease in
            self?.workspaceManager.recordReconcileEvent(
                .focusLeaseChanged(
                    lease: lease,
                    source: .focusPolicy
                )
            )
            self?.surfaceReconciler.reapplyParkingEdgeMasks()
        }
        ownedWindowRegistry.onWindowWillClose = { [weak self] in
            self?.releaseStaleOwnedSurfaceFocus()
        }
    }

    func setHotkeyRecordingActive(_ active: Bool) {
        hotkeys.setCommandHotkeysSuspended(active)
        refreshHotkeyFailureSnapshots()
    }

    func presentSeparateSpacesAlert() {
        Task { @MainActor in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Enable “Displays have separate Spaces”")
            alert.informativeText = String(localized:
                "OmniWM requires the macOS setting “Displays have separate Spaces.” Turn it on in System Settings > Desktop & Dock > Mission Control, then log out and back in. Window management stays paused until it is enabled."
            )
            alert.addButton(withTitle: String(localized: "OK"))
            _ = alert.runModal()
        }
    }

    func updateHotkeyBindings(_ bindings: [HotkeyBinding], force: Bool = false) {
        let enabledBindings = bindings.filter {
            !$0.command.isPresentationLocal && settings.isCommandFeatureEnabled($0.command)
        }
        hotkeys.updateBindings(
            enabledBindings,
            force: force
        )
        if presentationShortcutCache.updateBindings(settings.hotkeyBindings, effectiveBindings: enabledBindings) {
            refreshOpenPresentationShortcuts()
        }
        refreshHotkeyFailureSnapshots()
    }

    func presentationShortcuts() -> PresentationShortcuts {
        presentationShortcutCache.shortcuts
    }

    func presentationShortcutLayoutDidChange(_ layout: [UInt16: UInt16]) {
        guard presentationShortcutCache.updateLayout(layout) else { return }
        refreshOpenPresentationShortcuts()
    }

    private func refreshOpenPresentationShortcuts() {
        windowActionHandlerStorage?.refreshOverviewShortcutsIfActive()
    }
}
