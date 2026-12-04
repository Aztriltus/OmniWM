// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension WMController {
    func configureInputRouting() {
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
        hotkeys.onInvocation = { [weak self] invocation in
            guard let self else { return }
            if !eventIntake.enqueue(.hotkeyInvocation(invocation)) {
                _ = CommandHandler.handleHotkeyInvocation(invocation, controller: self)
            }
        }
    }

    func configureSurfaceCallbacks() {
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
            // Overview's capture list stays warm, so opening it never waits on a ScreenCaptureKit query.
            PreviewCaptureCoordinator.shared.scheduleContentRefresh()
            OverviewGeometryClock.noteChange()
        }
        workspaceManager.onWindowRemoved = { [weak self] entry in
            self?.windowActionHandlerStorage?.handleOverviewWindowRemoved(entry)
            self?.niriEdgePictures.remove(entry.token)
            PreviewCaptureCoordinator.shared.windowRemoved(entry.token)
            OverviewGeometryClock.noteChange()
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

    func presentSeparateSpacesAlert() {
        Task { @MainActor in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Turn on “Displays have separate Spaces”")
            alert.informativeText = String(localized: "It’s under Mission Control in Desktop & Dock. Then log out and back in.")
            alert.addButton(withTitle: String(localized: "Open Desktop & Dock"))
            alert.addButton(withTitle: String(localized: "Not now"))
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")
            {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
