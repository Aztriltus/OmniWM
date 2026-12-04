// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
final class OverviewInputSession {
    private let environment: OverviewEnvironment
    private weak var wmController: WMController?
    private var localEventMonitor: Any?
    private var applicationActivationObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var inputHandler: OverviewInputHandler?
    private var onApplicationActivated: ((pid_t?) -> Void)?
    private var onDisplayChange: (() -> Void)?

    init(environment: OverviewEnvironment, wmController: WMController) {
        self.environment = environment
        self.wmController = wmController
    }

    func start(
        inputHandler: OverviewInputHandler?,
        onApplicationActivated: @escaping (pid_t?) -> Void,
        onDisplayChange: @escaping () -> Void
    ) {
        self.inputHandler = inputHandler
        self.onApplicationActivated = onApplicationActivated
        self.onDisplayChange = onDisplayChange
        installLocalEventMonitor()
        installApplicationActivationObserver()
        installScreenParametersObserver()
    }

    func stop() {
        removeLocalEventMonitor()
        removeApplicationActivationObserver()
        removeScreenParametersObserver()
        inputHandler = nil
        onApplicationActivated = nil
        onDisplayChange = nil
    }

    private func installLocalEventMonitor() {
        removeLocalEventMonitor()
        localEventMonitor = environment.addLocalEventMonitor([.keyDown, .magnify]) { [weak self] event in
            guard let self else { return event }
            let handled = OverviewMainThreadProfiler.shared.measure(.overviewInput) {
                if event.type == .magnify {
                    self.inputHandler?.handleMagnification(event) == true
                } else {
                    self.inputHandler?.handleKeyDown(event) == true
                }
            }
            return handled ? nil : event
        }
    }

    private func removeLocalEventMonitor() {
        if let localEventMonitor {
            environment.removeEventMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
    }

    /// Overview's panel never becomes key in the normal path and the app is never activated for it, so another app
    /// taking over shows only as that app becoming active (`NSWorkspace.didActivateApplicationNotification`).
    private func installApplicationActivationObserver() {
        removeApplicationActivationObserver()
        applicationActivationObserver = environment.workspaceNotificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .processIdentifier
            MainActor.assumeIsolated {
                self?.onApplicationActivated?(pid)
            }
        }
    }

    private func removeApplicationActivationObserver() {
        if let applicationActivationObserver {
            environment.workspaceNotificationCenter.removeObserver(applicationActivationObserver)
            self.applicationActivationObserver = nil
        }
    }

    private func installScreenParametersObserver() {
        removeScreenParametersObserver()
        screenParametersObserver = environment.notificationCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onDisplayChange?()
            }
        }
    }

    private func removeScreenParametersObserver() {
        if let screenParametersObserver {
            environment.notificationCenter.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
    }
}
