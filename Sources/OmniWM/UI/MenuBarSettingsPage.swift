// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct MenuBarSettingsPage: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @Environment(SettingsNavigationModel.self) private var navigation

    private var selection: Binding<String> {
        Binding(get: { navigation.route.tab ?? "status" }, set: { navigation.selectTab($0) })
    }

    var body: some View {
        SettingsTabs(
            selection: selection,
            tabs: [
                ("macOS Status Item", "status"),
                ("Status Menu", "statusMenu")
            ]
        ) { tab in
            if tab == "statusMenu" {
                StatusMenuSettingsTab(settings: settings)
            } else {
                Form {
                    Section("Status Bar") {
                        Toggle("Show OmniWM in Menu Bar", isOn: Bindable(settings.statusBar).enabled)
                            .id("Show OmniWM in Menu Bar")
                            .settingsField(.statusBarEnabled)
                            .help(
                                "When off, open Settings with its shortcut or by opening OmniWM again"
                            )
                            .onChange(of: settings.statusBar.enabled) { _, _ in
                                controller.statusBarController?.applyStatusItemVisibility()
                            }
                        Toggle("Show Focused App", isOn: Bindable(settings.statusBar).showAppNames)
                            .id("Show Focused App")
                            .settingsField(.statusBarShowAppNames)
                            .onChange(of: settings.statusBar.showAppNames) { _, _ in
                                controller.refreshStatusBar()
                            }
                        Toggle("Show Menu Bar Icon", isOn: Bindable(settings.statusBar).showIcon)
                            .id("Show Menu Bar Icon")
                            .settingsField(.statusBarShowIcon)
                            .onChange(of: settings.statusBar.showIcon) { _, _ in
                                controller.refreshStatusBar()
                            }
                            .disabled(!settings.statusBar.showAppNames)
                        SettingsCaption(
                            localized: "Controls the app’s item in the macOS menu bar. Show Focused App adds the focused app’s name next to the icon."
                        )
                    }
                    .id("Status Bar")
                }
                .formStyle(.grouped)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}
