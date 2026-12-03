// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct MonitorNiriSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    let monitor: MonitorOverrideTarget

    private func updateSetting(_ update: (inout MonitorNiriSettings) -> Void) {
        var ms = monitor.settings(in: settings.niri.monitorOverrides) ?? MonitorNiriSettings(monitorName: monitor.name)
        update(&ms)
        monitor.store(ms.hasOverrides ? ms : nil, in: &settings.niri.monitorOverrides)
        controller.updateMonitorNiriSettings()
    }

    var body: some View {
        let ms = monitor.settings(in: settings.niri.monitorOverrides)
        let row = ms?.id.uuidString
        Section("Niri Layout") {
            OverridableToggle(
                field: .init(.monitorNiriOverrides, row: row, leaf: "infiniteLoop"),
                label: String(localized: "Infinite Loop Navigation"),
                value: ms?.infiniteLoop,
                globalValue: settings.niri.infiniteLoop,
                onChange: { newValue in updateSetting { $0.infiniteLoop = newValue } },
                onReset: { updateSetting { $0.infiniteLoop = nil } }
            )

            OverridablePicker(
                field: .init(.monitorNiriOverrides, row: row, leaf: "centerFocusedColumn"),
                label: String(localized: "Center Focused Column"),
                value: ms?.centerFocusedColumn,
                globalValue: settings.niri.centerFocusedColumn,
                options: CenterFocusedColumn.allCases,
                displayName: { $0.localizedDisplayName },
                onChange: { newValue in updateSetting { $0.centerFocusedColumn = newValue } },
                onReset: { updateSetting { $0.centerFocusedColumn = nil } }
            )

            OverridableToggle(
                field: .init(.monitorNiriOverrides, row: row, leaf: "alwaysCenterSingleColumn"),
                label: String(localized: "Always Center Single Column"),
                value: ms?.alwaysCenterSingleColumn,
                globalValue: settings.niri.alwaysCenterSingleColumn,
                onChange: { newValue in updateSetting { $0.alwaysCenterSingleColumn = newValue } },
                onReset: { updateSetting { $0.alwaysCenterSingleColumn = nil } }
            )

            OverridableToggle(
                field: .init(.monitorNiriOverrides, row: row, leaf: "allowOverscroll"),
                label: String(localized: "Allow Overscroll"),
                value: ms?.allowOverscroll,
                globalValue: settings.niri.allowOverscroll,
                onChange: { newValue in updateSetting { $0.allowOverscroll = newValue } },
                onReset: { updateSetting { $0.allowOverscroll = nil } }
            )

            OverridableSlider(
                field: .init(.monitorNiriOverrides, row: row, leaf: "overscrollVisibleStripPercent"),
                label: String(localized: "Overscroll Visible Strip"),
                value: ms?.overscrollVisibleStripPercent.map(Double.init),
                globalValue: Double(settings.niri.overscrollVisibleStripPercent),
                range: 1 ... 100,
                step: 1,
                formatter: { "\(Int($0))%" },
                onChange: { newValue in updateSetting { $0.overscrollVisibleStripPercent = Int(newValue) } },
                onReset: { updateSetting { $0.overscrollVisibleStripPercent = nil } }
            )
            .disabled(!(ms?.allowOverscroll ?? settings.niri.allowOverscroll) &&
                (monitor.monitor != nil || ms?.overscrollVisibleStripPercent == nil))

            SingleWindowFitControls(
                label: String(localized: "Single Window"),
                field: .monitorNiriOverrides,
                row: row,
                fit: ms?.singleWindowFit ?? settings.niri.singleWindowFit,
                modes: SingleWindowFit.niriModes,
                isOverridden: ms?.singleWindowFit != nil,
                onChange: { newValue in updateSetting { $0.singleWindowFit = newValue } },
                onReset: { updateSetting { $0.singleWindowFit = nil } }
            )

            OverridableSlider(
                field: .init(.monitorNiriOverrides, row: row, leaf: "edgePeekPercent"),
                label: String(localized: "Peripheral Vision"),
                value: ms?.edgePeekPercent,
                globalValue: settings.niri.edgePeekPercent,
                range: 0 ... 10,
                step: 0.5,
                formatter: { $0.formatted(.number.precision(.fractionLength(0 ... 1))) + "%" },
                onChange: { newValue in updateSetting { $0.edgePeekPercent = newValue } },
                onReset: { updateSetting { $0.edgePeekPercent = nil } }
            )

            SettingsCaption(
                localized: "Keeps part of the next window in view at each strip edge that has more windows. Columns and resizes leave room for it unless a window needs more space. A share of the display’s width for horizontal strips or height for vertical strips; at 0%, peeking is off."
            )
        }
        .id("Niri Layout")
    }
}
