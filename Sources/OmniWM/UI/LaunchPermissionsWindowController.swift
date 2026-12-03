// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
import CoreGraphics
import Observation
import SwiftUI

enum LaunchPermissionKind: CaseIterable, Identifiable {
    case accessibility
    case inputMonitoring
    case screenRecording

    var id: Self {
        self
    }

    var isRequired: Bool {
        self != .screenRecording
    }

    var title: String {
        switch self {
        case .accessibility: String(localized: "Accessibility")
        case .inputMonitoring: String(localized: "Input Monitoring")
        case .screenRecording: String(localized: "Screen Recording")
        }
    }

    /// One line on what the permission is for.
    var purpose: String {
        switch self {
        case .accessibility: String(localized: "Move and resize windows")
        case .inputMonitoring: String(localized: "Keyboard shortcuts")
        case .screenRecording: String(localized: "Overview pictures, optional")
        }
    }

    var settingsURL: URL? {
        let pane = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .screenRecording: "Privacy_ScreenCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)")
    }
}

struct LaunchPermissionSnapshot: Equatable {
    var accessibilityGranted: Bool
    var inputMonitoringGranted: Bool
    var screenRecordingGranted: Bool

    var requiredGranted: Bool {
        accessibilityGranted && inputMonitoringGranted
    }

    var allGranted: Bool {
        requiredGranted && screenRecordingGranted
    }

    func needsPrompt(screenRecordingDeclined: Bool) -> Bool {
        !requiredGranted || !(screenRecordingGranted || screenRecordingDeclined)
    }

    func isGranted(_ kind: LaunchPermissionKind) -> Bool {
        switch kind {
        case .accessibility: accessibilityGranted
        case .inputMonitoring: inputMonitoringGranted
        case .screenRecording: screenRecordingGranted
        }
    }
}

struct LaunchPermissionEnvironment {
    let accessibilityGranted: @MainActor () -> Bool
    let requestAccessibility: @MainActor () -> Void
    let inputMonitoringGranted: @MainActor () -> Bool
    let requestInputMonitoring: @MainActor () -> Void
    let screenRecordingGranted: @MainActor () -> Bool
    let requestScreenRecording: @MainActor () -> Void

    @MainActor
    static var live: Self {
        Self(
            accessibilityGranted: AXIsProcessTrusted,
            requestAccessibility: {
                let options: NSDictionary = [axTrustedCheckOptionPrompt as NSString: true]
                _ = AXIsProcessTrustedWithOptions(options)
            },
            inputMonitoringGranted: HotkeyCenter.inputMonitoringAccessGranted,
            requestInputMonitoring: { _ = HotkeyCenter.requestInputMonitoringAccess() },
            screenRecordingGranted: { ScreenCapturePermissionMonitor.shared.refresh() },
            requestScreenRecording: { _ = CGRequestScreenCaptureAccess() }
        )
    }

    @MainActor
    func snapshot() -> LaunchPermissionSnapshot {
        LaunchPermissionSnapshot(
            accessibilityGranted: accessibilityGranted(),
            inputMonitoringGranted: inputMonitoringGranted(),
            screenRecordingGranted: screenRecordingGranted()
        )
    }
}

@MainActor @Observable
final class LaunchPermissionsModel {
    private(set) var snapshot: LaunchPermissionSnapshot
    @ObservationIgnored private let environment: LaunchPermissionEnvironment
    @ObservationIgnored private let runtimeState: RuntimeStateStore

    init(environment: LaunchPermissionEnvironment = .live, runtimeState: RuntimeStateStore) {
        self.environment = environment
        self.runtimeState = runtimeState
        snapshot = environment.snapshot()
    }

    var needsPrompt: Bool {
        snapshot.needsPrompt(screenRecordingDeclined: runtimeState.screenRecordingPromptDeclined)
    }

    func refresh() {
        let next = environment.snapshot()
        if next != snapshot { snapshot = next }
    }

    func request(_ kind: LaunchPermissionKind) {
        switch kind {
        case .accessibility: environment.requestAccessibility()
        case .inputMonitoring: environment.requestInputMonitoring()
        case .screenRecording: environment.requestScreenRecording()
        }
        refresh()
    }

    /// True when the required permissions are granted. With `declineScreenRecording`, an ungranted Screen
    /// Recording is not asked about again.
    func confirmStart(declineScreenRecording: Bool = false) -> Bool {
        refresh()
        guard snapshot.requiredGranted else { return false }
        if declineScreenRecording, !snapshot.screenRecordingGranted {
            runtimeState.screenRecordingPromptDeclined = true
        }
        return true
    }
}

@MainActor
final class LaunchPermissionsWindowController {
    private let presenter: HostedWindowPresenter
    private let model: LaunchPermissionsModel
    private var startAction: (@MainActor () -> Void)?
    private var quitAction: (@MainActor () -> Void)?

    init(
        environment: LaunchPermissionEnvironment = .live,
        ownedWindowRegistry: OwnedWindowRegistry = .shared,
        runtimeState: RuntimeStateStore
    ) {
        presenter = HostedWindowPresenter(ownedWindowRegistry: ownedWindowRegistry)
        model = LaunchPermissionsModel(environment: environment, runtimeState: runtimeState)
    }

    var needsPrompt: Bool {
        model.needsPrompt
    }

    /// Closes itself once the permissions are granted. Closing it by hand starts the app when the required
    /// ones are granted and quits it otherwise.
    func show(
        onStart: @escaping @MainActor () -> Void,
        onQuit: @escaping @MainActor () -> Void
    ) {
        startAction = onStart
        quitAction = onQuit
        model.refresh()
        presenter.present(
            title: String(localized: "ZmniWM permissions"),
            styleMask: [.titled, .closable],
            contentSize: NSSize(width: 460, height: 220),
            minSize: NSSize(width: 460, height: 120),
            configure: { window in
                window.collectionBehavior = [.moveToActiveSpace]
                if let view = window.contentViewController?.view {
                    window.setContentSize(view.fittingSize)
                }
            },
            onWillClose: { [weak self] in
                self?.closedByUser()
            },
            content: {
                LaunchPermissionsView(model: model, onFinish: { [weak self] in self?.start() })
            }
        )
    }

    private func start() {
        guard let startAction, model.confirmStart() else { return }
        clearActions()
        presenter.close()
        startAction()
    }

    private func closedByUser() {
        guard let startAction, let quitAction else { return }
        clearActions()
        if model.confirmStart(declineScreenRecording: true) {
            startAction()
        } else {
            quitAction()
        }
    }

    private func clearActions() {
        startAction = nil
        quitAction = nil
    }
}

struct LaunchPermissionsView: View {
    let model: LaunchPermissionsModel
    let onFinish: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 18) {
            ForEach(LaunchPermissionKind.allCases) { kind in
                LaunchPermissionRow(
                    kind: kind,
                    granted: model.snapshot.isGranted(kind),
                    onOpen: {
                        model.request(kind)
                        if let url = kind.settingsURL { NSWorkspace.shared.open(url) }
                    }
                )
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(.background)
        .onAppear(perform: model.refresh)
        .onChange(of: model.snapshot.requiredGranted) { _, granted in
            if granted { onFinish() }
        }
        .onChange(of: model.snapshot.allGranted) { _, granted in
            if granted { onFinish() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            model.refresh()
        }
    }
}

private struct LaunchPermissionRow: View {
    let kind: LaunchPermissionKind
    let granted: Bool
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(granted ? Color.green : Color.secondary)
                .frame(width: 28)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.headline)
                Text(kind.purpose)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(granted ? String(localized: "Allowed") : String(localized: "Not allowed"))

            Spacer(minLength: 12)

            if !granted {
                Button("Open settings", action: onOpen)
                    .accessibilityLabel("Open \(kind.title) settings")
                    .transition(.opacity)
            }
        }
        .animation(.smooth, value: granted)
    }
}
