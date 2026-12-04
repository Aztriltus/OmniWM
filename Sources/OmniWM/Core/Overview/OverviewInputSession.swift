// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
final class OverviewInputSession {
    private let environment: OverviewEnvironment
    private weak var wmController: WMController?
    private var localEventMonitor: Any?
    private var applicationDidResignObserver: NSObjectProtocol?
    private var panelDidResignKeyObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var inputHandler: OverviewInputHandler?
    private var onResignActive: (() -> Void)?
    private var onDisplayChange: (() -> Void)?

    init(environment: OverviewEnvironment, wmController: WMController) {
        self.environment = environment
        self.wmController = wmController
    }

    func start(
        inputHandler: OverviewInputHandler?,
        onResignActive: @escaping () -> Void,
        onDisplayChange: @escaping () -> Void
    ) {
        self.inputHandler = inputHandler
        self.onResignActive = onResignActive
        self.onDisplayChange = onDisplayChange
        installLocalEventMonitor()
        installApplicationDidResignObserver()
        installScreenParametersObserver()
    }

    func stop() {
        removeLocalEventMonitor()
        removeApplicationDidResignObserver()
        removeScreenParametersObserver()
        inputHandler = nil
        onResignActive = nil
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

    private func installApplicationDidResignObserver() {
        removeApplicationDidResignObserver()
        applicationDidResignObserver = environment.notificationCenter.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onResignActive?()
            }
        }
        // The app is never activated for Overview (its panel is non-activating), so another app taking over shows as
        // the panel losing key status rather than this app resigning active. Key moving to another Overview panel
        // (a click on another display) is not a dismissal.
        panelDidResignKeyObserver = environment.notificationCenter.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let isOverviewPanel = notification.object is OverviewWindow
            MainActor.assumeIsolated {
                guard isOverviewPanel else { return }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.onResignActive != nil, !(NSApp.keyWindow is OverviewWindow) else { return }
                        self.onResignActive?()
                    }
                }
            }
        }
    }

    private func removeApplicationDidResignObserver() {
        if let applicationDidResignObserver {
            environment.notificationCenter.removeObserver(applicationDidResignObserver)
            self.applicationDidResignObserver = nil
        }
        if let panelDidResignKeyObserver {
            environment.notificationCenter.removeObserver(panelDidResignKeyObserver)
            self.panelDidResignKeyObserver = nil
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
