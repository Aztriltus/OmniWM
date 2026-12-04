// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// One window, one page: start at login, the modifier keys with the shortcut list, the kinds of
/// screen connected right now, and the apps that float. Every change applies as it is made.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private static let contentWidth: CGFloat = 520
    private static let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]

    private let presenter = HostedWindowPresenter()
    private let screens = SettingsScreens()
    private var screenObserver: (any NSObjectProtocol)?

    func show(settings: SettingsStore, controller: WMController) {
        if presenter.window == nil {
            screens.kinds = Self.connectedKinds(controller: controller)
        }
        let content = SettingsView(settings: settings, controller: controller, screens: screens)
        presenter.present(
            title: String(localized: "ZmniWM settings"),
            styleMask: [.titled, .closable, .miniaturizable],
            contentSize: NSSize(
                width: Self.contentWidth,
                height: Self.fittedContentHeight(of: content, width: Self.contentWidth, on: NSScreen.main)
            ),
            minSize: NSSize(width: Self.contentWidth, height: 480),
            configure: { $0.styleMask.insert(.resizable) },
            onWillClose: { [weak self] in self?.stopWatchingScreens() },
            onPresented: { [weak self] _ in
                self?.watchScreens(settings: settings, controller: controller)
            }
        ) {
            content
        }
    }

    func close() {
        presenter.close()
    }

    /// The kinds of the screens connected now; with none, the kind being tiled.
    private static func connectedKinds(controller: WMController) -> [ScreenKind] {
        ScreenKind.shown(forConnected: Monitor.current().map(\.screenKind), fallback: controller.activeScreenKind)
    }

    /// While the window is open, a screen connected or disconnected changes which kinds it lists, and the window
    /// follows to the new height.
    private func watchScreens(settings: SettingsStore, controller: WMController) {
        stopWatchingScreens()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self, weak settings, weak controller] _ in
            MainActor.assumeIsolated {
                guard let self, let settings, let controller else { return }
                let kinds = Self.connectedKinds(controller: controller)
                guard kinds != self.screens.kinds else { return }
                self.screens.kinds = kinds
                self.fitWindow(settings: settings, controller: controller)
            }
        }
    }

    private func stopWatchingScreens() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
    }

    /// Resizes the window to its content, keeping the title bar where it is.
    private func fitWindow(settings: SettingsStore, controller: WMController) {
        guard let window = presenter.window else { return }
        let width = window.contentRect(forFrameRect: window.frame).width
        let height = Self.fittedContentHeight(
            of: SettingsView(settings: settings, controller: controller, screens: screens),
            width: width,
            on: window.screen ?? NSScreen.main
        )
        var frame = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: width, height: height))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.y = min(max(frame.origin.y, visible.minY), max(visible.minY, visible.maxY - frame.height))
        }
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// The height the page needs at `width`, or what the screen can show of it; past that the page scrolls.
    private static func fittedContentHeight(of content: SettingsView, width: CGFloat, on screen: NSScreen?) -> CGFloat {
        let probe = NSHostingController(rootView: content.fixedSize(horizontal: false, vertical: true))
        let ideal = probe.sizeThatFits(in: NSSize(width: width, height: .greatestFiniteMagnitude)).height.rounded(.up)
        guard let screen else { return ideal }
        let chrome = NSWindow.frameRect(forContentRect: .zero, styleMask: styleMask).height
        return min(ideal, screen.visibleFrame.height - chrome)
    }
}

/// The kinds of screen the settings page lists.
@MainActor @Observable
final class SettingsScreens {
    var kinds: [ScreenKind] = []
}

struct SettingsView: View {
    let settings: SettingsStore
    let controller: WMController
    let screens: SettingsScreens
    @State private var loginItems = LoginItemManager()

    var body: some View {
        Form {
            Section {
                Toggle(
                    String(localized: "Start at login"),
                    isOn: Binding(get: { loginItems.isEnabled }, set: { loginItems.setEnabled($0) })
                )
                if loginItems.requiresApproval || loginItems.lastErrorDescription != nil {
                    LabeledContent(
                        loginItems.requiresApproval
                            ? String(localized: "Needs approval")
                            : String(localized: "Couldn’t change this")
                    ) {
                        Button(String(localized: "Open Login Items")) {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }
            Section(String(localized: "Shortcuts")) {
                LabeledContent(String(localized: "Modifier keys")) {
                    ModifierRecorder(modifier: Binding(
                        get: { settings.shortcutModifier },
                        set: { settings.shortcutModifier = $0 }
                    ))
                }
                ShortcutList(modifier: settings.shortcutModifier)
            }
            Section(String(localized: "Screens")) {
                ForEach(screens.kinds, id: \.self) { kind in
                    ScreenRow(
                        kind: kind,
                        profile: settings.profile(for: kind),
                        isInUse: controller.activeScreenKind == kind,
                        onChange: settings.setProfile
                    )
                }
            }
            Section(String(localized: "Apps that float")) {
                FloatingAppsList(apps: Binding(
                    get: { settings.floatingApps },
                    set: { settings.floatingApps = $0 }
                ))
            }
        }
        .formStyle(.grouped)
        .onAppear { loginItems.refresh() }
    }
}

private struct ScreenRow: View {
    let kind: ScreenKind
    let profile: ScreenProfile
    let isInUse: Bool
    let onChange: (ScreenProfile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(kind.title)
                Spacer()
                if isInUse {
                    Text("In use")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            DivisionToggles(profile: profile, onChange: onChange)
            OpeningWidthChips(profile: profile, onChange: onChange)
            RowsChips(profile: profile, onChange: onChange)
        }
        .padding(.vertical, 4)
    }
}

/// Two columns of the shortcuts, drawn with the current modifier.
private struct ShortcutList: View {
    let modifier: ShortcutModifier

    var body: some View {
        let shortcuts = ShortcutTable.all
        let half = (shortcuts.count + 1) / 2
        HStack(alignment: .top, spacing: 24) {
            column(Array(shortcuts[..<half]))
            column(Array(shortcuts[half...]))
        }
        .font(.callout)
    }

    private func column(_ shortcuts: [Shortcut]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            ForEach(shortcuts, id: \.action) { shortcut in
                GridRow {
                    Text(verbatim: shortcut.display(with: modifier))
                        .monospaced()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(shortcut.spokenDisplay(with: modifier))
                    Text(shortcut.label)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Captures a modifier-only combination: hold the keys, then let go.
private struct ModifierRecorder: View {
    @Binding var modifier: ShortcutModifier
    @State private var isRecording = false
    @State private var held: NSEvent.ModifierFlags = []
    @State private var peak: NSEvent.ModifierFlags = []
    @State private var monitor: Any?

    var body: some View {
        Button(action: toggleRecording) {
            if isRecording, held.isEmpty {
                Text("Press keys")
                    .frame(minWidth: 80)
            } else {
                Text(verbatim: label)
                    .monospaced()
                    .frame(minWidth: 80)
            }
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .accentColor : nil)
        .accessibilityLabel(String(localized: "Modifier keys"))
        .accessibilityValue(isRecording ? "" : modifier.spokenKeys)
        .onDisappear(perform: stopRecording)
    }

    private var label: String {
        isRecording ? Self.symbols(for: held) : modifier.symbols
    }

    private static func symbols(for flags: NSEvent.ModifierFlags) -> String {
        ShortcutModifier.Key.allCases.filter { key in
            switch key {
            case .control: flags.contains(.control)
            case .option: flags.contains(.option)
            case .shift: flags.contains(.shift)
            case .command: flags.contains(.command)
            }
        }
        .map(\.symbol)
        .joined()
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        held = []
        peak = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handle(event)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            // Escape cancels; any other key is not part of a modifier combination.
            if event.keyCode == 53 { stopRecording() }
            return
        }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        held = flags
        peak.formUnion(flags)
        guard flags.isEmpty, !peak.isEmpty else { return }
        if let recorded = ShortcutModifier(eventFlags: peak) {
            modifier = recorded
            stopRecording()
        } else {
            // Shift is never part of the combination (the move shortcuts add it themselves); keep listening.
            peak = []
        }
    }
}

/// Apps whose windows always float, with + and − like the rest of macOS.
private struct FloatingAppsList: View {
    @Binding var apps: [String]
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(apps, id: \.self, selection: $selection) { bundleId in
                AppRow(bundleId: bundleId)
            }
            .frame(minHeight: 120)
            HStack(spacing: 0) {
                Button(action: addApp) {
                    Image(systemName: "plus")
                        .frame(width: 20, height: 20)
                }
                .accessibilityLabel(String(localized: "Add app"))
                Button(action: removeSelected) {
                    Image(systemName: "minus")
                        .frame(width: 20, height: 20)
                }
                .accessibilityLabel(String(localized: "Remove app"))
                .disabled(selection == nil)
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(.top, 6)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        apps = apps + added.filter { !apps.contains($0) }
    }

    private func removeSelected() {
        guard let selection else { return }
        apps.removeAll { $0 == selection }
        self.selection = nil
    }
}

private struct AppRow: View {
    let bundleId: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
        HStack(spacing: 8) {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .application))
                .resizable()
                .frame(width: 20, height: 20)
            Text(verbatim: url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleId)
        }
    }
}

private extension ShortcutModifier {
    /// "Control, Command", for VoiceOver.
    var spokenKeys: String {
        keys.map(\.spokenName).joined(separator: ", ")
    }
}

private extension ShortcutModifier.Key {
    var spokenName: String {
        switch self {
        case .control: "Control"
        case .option: "Option"
        case .shift: "Shift"
        case .command: "Command"
        }
    }
}

private extension Shortcut {
    /// The combination in words, for VoiceOver: "Control, Shift, Command, Left arrow".
    func spokenDisplay(with modifier: ShortcutModifier) -> String {
        let keys = ShortcutModifier.Key.allCases
            .filter { modifier.contains($0) || ($0 == .shift && addsShift) }
            .map(\.spokenName)
        return (keys + [spokenKey]).joined(separator: ", ")
    }

    private var spokenKey: String {
        switch keyLabel {
        case "←": "Left arrow"
        case "→": "Right arrow"
        case "↑": "Up arrow"
        case "↓": "Down arrow"
        case "↩": "Return"
        case "=": "Equals"
        case "-": "Minus"
        default: keyLabel
        }
    }
}
