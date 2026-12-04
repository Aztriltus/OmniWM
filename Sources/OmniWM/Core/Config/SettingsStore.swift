// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import Observation

/// The live copy of the user's settings. Every change is written to `settings.json` straight away.
@MainActor @Observable
final class SettingsStore {
    enum Change {
        case shortcutModifier
        case screens
        case floatingApps
    }

    private(set) var values: SettingsFile
    /// The one internal workspace. Not a setting.
    @ObservationIgnored let workspaces = WorkspaceSettings()
    @ObservationIgnored private let fileStore: SettingsFileStore?
    @ObservationIgnored private let runtimeState: RuntimeStateStore
    @ObservationIgnored private(set) var ruleSet: EffectiveAppRules
    /// Called after each change, once the new value is in place.
    @ObservationIgnored var onChange: ((Change) -> Void)?

    /// `fileStore` nil keeps everything in memory (tests).
    init(fileStore: SettingsFileStore? = nil, runtimeState: RuntimeStateStore = RuntimeStateStore()) {
        self.fileStore = fileStore
        self.runtimeState = runtimeState
        let values = fileStore?.load() ?? SettingsFile()
        self.values = values
        ruleSet = EffectiveAppRules(configured: Self.appRules(floatingApps: values.floatingApps))
    }

    var settingsFileURL: URL? {
        fileStore?.fileURL
    }

    var shortcutModifier: ShortcutModifier {
        get { values.shortcutModifier }
        set {
            guard newValue != values.shortcutModifier else { return }
            values.shortcutModifier = newValue
            commit(.shortcutModifier)
        }
    }

    var screens: SettingsFile.Screens {
        values.screens
    }

    func profile(for kind: ScreenKind) -> ScreenProfile {
        values.screens.profile(for: kind)
    }

    func profile(for monitor: Monitor) -> ScreenProfile {
        profile(for: monitor.screenKind)
    }

    func setProfile(_ profile: ScreenProfile) {
        guard profile != values.screens.profile(for: profile.kind) else { return }
        values.screens.setProfile(profile)
        commit(.screens)
    }

    var floatingApps: [String] {
        get { values.floatingApps }
        set {
            let normalized = SettingsFile.normalizedApps(newValue)
            guard normalized != values.floatingApps else { return }
            values.floatingApps = normalized
            ruleSet.setConfiguredRules(Self.appRules(floatingApps: normalized))
            commit(.floatingApps)
        }
    }

    /// The built-in minimum sizes, then one float rule per floating app.
    var effectiveAppRules: [AppRule] {
        ruleSet.effective
    }

    var appRulesRevision: UInt64 {
        ruleSet.snapshot.revision
    }

    var appRulesDiagnosticSnapshot: WindowClassificationRulesSnapshot {
        ruleSet.snapshot
    }

    static func appRules(floatingApps: [String]) -> [AppRule] {
        FixedSettings.appMinimumSizeRules + floatingApps.map { AppRule(bundleId: $0, layout: .float) }
    }

    private func commit(_ change: Change) {
        save()
        onChange?(change)
    }

    private func save() {
        guard let fileStore else { return }
        do {
            try fileStore.save(values)
        } catch {
            Log.config.error("Could not save settings: \(error.localizedDescription)")
        }
    }

    func flushNow() {
        runtimeState.flushNow()
    }
}

extension SettingsStore {
    func loadPersistedWindowRestoreCatalog() -> PersistedWindowRestoreCatalog {
        runtimeState.windowRestoreCatalog ?? .empty
    }

    func savePersistedWindowRestoreCatalog(_ catalog: PersistedWindowRestoreCatalog) {
        runtimeState.windowRestoreCatalog = catalog.entries.isEmpty ? nil : catalog
    }

    /// The desktop tile's remembered width and place per kind of screen: app state, not a setting.
    var desktopTileMemory: DesktopTileMemory {
        get { runtimeState.desktopTileMemory }
        set { runtimeState.desktopTileMemory = newValue }
    }
}

extension Monitor {
    var screenKind: ScreenKind {
        ScreenKind.classify(isBuiltIn: isBuiltIn, widthInPoints: Double(visibleFrame.width))
    }
}
