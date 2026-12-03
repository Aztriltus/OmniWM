// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One window, one page: start at login, the shortcut modifier with the shortcut list, the three
/// kinds of screen, and the apps that float. Every change applies as it is made.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private let presenter = HostedWindowPresenter()

    func show(settings: SettingsStore, controller: WMController) {
        presenter.present(
            title: String(localized: "ZmniWM Settings"),
            styleMask: [.titled, .closable, .miniaturizable],
            contentSize: NSSize(width: 520, height: 680),
            minSize: NSSize(width: 520, height: 480),
            configure: { $0.styleMask.insert(.resizable) }
        ) {
            SettingsView(settings: settings, controller: controller)
        }
    }

    func close() {
        presenter.close()
    }
}

struct SettingsView: View {
    let settings: SettingsStore
    let controller: WMController
    @State private var loginItems = LoginItemManager()

    var body: some View {
        Form {
            Section {
                Toggle(
                    String(localized: "Start at login"),
                    isOn: Binding(get: { loginItems.isEnabled }, set: { loginItems.setEnabled($0) })
                )
            }
            Section(String(localized: "Shortcut modifier")) {
                ModifierRecorder(modifier: Binding(
                    get: { settings.shortcutModifier },
                    set: { settings.shortcutModifier = $0 }
                ))
                ShortcutList(modifier: settings.shortcutModifier)
            }
            Section(String(localized: "Screens")) {
                ForEach(ScreenKind.allCases, id: \.self) { kind in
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
            HStack(spacing: 6) {
                Text(kind.title)
                if isInUse {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel(String(localized: "In use"))
                }
            }
            DivisionToggles(profile: profile, onChange: onChange)
            OpeningWidthPicker(profile: profile, onChange: onChange)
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
        HStack {
            Button(action: toggleRecording) {
                Text(verbatim: label)
                    .monospaced()
                    .frame(minWidth: 80)
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)
            Spacer()
        }
        .onDisappear(perform: stopRecording)
    }

    private var label: String {
        guard isRecording else { return modifier.symbols }
        let symbols = Self.symbols(for: held)
        return symbols.isEmpty ? "…" : symbols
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
