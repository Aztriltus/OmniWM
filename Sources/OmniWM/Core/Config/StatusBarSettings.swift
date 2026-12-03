// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Observation

@MainActor @Observable
final class StatusBarSettings {
    private nonisolated static let defaults = SettingsExport.StatusBar.defaults()
    @ObservationIgnored var onChange: (() -> Void)?

    var showAppNames = StatusBarSettings.defaults.showAppNames {
        didSet { onChange?() }
    }

    var showIcon = StatusBarSettings.defaults.showIcon ?? true {
        didSet { onChange?() }
    }

    var enabled = StatusBarSettings.defaults.enabled ?? true {
        didSet { onChange?() }
    }

    func export() -> SettingsExport.StatusBar {
        SettingsExport.StatusBar(
            showAppNames: showAppNames,
            showIcon: showIcon,
            enabled: enabled
        )
    }

    func apply(_ values: SettingsExport.StatusBar) {
        showAppNames = values.showAppNames
        showIcon = values.showIcon ?? true
        enabled = values.enabled ?? true
    }
}
