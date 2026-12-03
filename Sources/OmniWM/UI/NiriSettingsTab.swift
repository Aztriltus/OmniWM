// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct NiriSettingsTab: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    @State private var selectedMonitor: MonitorOverrideTarget.ID?
    @State private var connectedMonitors: [Monitor] = Monitor.current()

    var body: some View {
        let choices = MonitorOverrideTarget.choices(
            monitors: connectedMonitors,
            layers: [settings.niri.monitorOverrides]
        )
        let selected = choices.first { $0.id == selectedMonitor }
        Form {
            MonitorScopeSection(
                selection: $selectedMonitor,
                choices: choices,
                rows: settings.niri.monitorOverrides,
                field: .monitorNiriOverrides,
                reset: { monitor in
                    monitor.store(nil, in: &settings.niri.monitorOverrides)
                    controller.updateMonitorNiriSettings()
                }
            )

            if let monitor = selected {
                MonitorNiriSettingsSection(
                    settings: settings,
                    controller: controller,
                    monitor: monitor
                )
            } else {
                GlobalNiriSettingsSection(
                    settings: settings,
                    controller: controller
                )
            }
        }
        .formStyle(.grouped)
        .onAppear { connectedMonitors = Monitor.current() }
        .onReceive(NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification))
        { _ in
            connectedMonitors = Monitor.current()
        }
    }
}

private struct GlobalNiriSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @State private var windowTilingSettingsProbe = WindowTilingSettingsProbe()

    var body: some View {
        Section("Niri Layout") {
            Toggle("Infinite Loop Navigation", isOn: Bindable(settings.niri).infiniteLoop)
                .id("Infinite Loop Navigation")
                .settingsField(.niriInfiniteLoop)
                .onChange(of: settings.niri.infiniteLoop) { _, newValue in
                    controller.updateNiriConfig(infiniteLoop: newValue)
                }

            Picker("Center Focused Column", selection: Bindable(settings.niri).centerFocusedColumn) {
                ForEach(CenterFocusedColumn.allCases, id: \.self) { mode in
                    Text(mode.localizedDisplayName).tag(mode)
                }
            }
            .id("Center Focused Column")
            .settingsField(.niriCenterFocusedColumn)
            .onChange(of: settings.niri.centerFocusedColumn) { _, newValue in
                controller.updateNiriConfig(centerFocusedColumn: newValue)
            }

            Toggle("Always Center Single Column", isOn: Bindable(settings.niri).alwaysCenterSingleColumn)
                .id("Always Center Single Column")
                .settingsField(.niriAlwaysCenterSingleColumn)
                .onChange(of: settings.niri.alwaysCenterSingleColumn) { _, newValue in
                    controller.updateNiriConfig(alwaysCenterSingleColumn: newValue)
                }

            SettingsCaption(localized: "Also centers a strip whose columns all fit on the display.")

            Toggle("Keep Strip Ends on Screen", isOn: Bindable(settings.niri).keepStripEndsOnScreen)
                .id("Keep Strip Ends on Screen")
                .settingsField(.niriKeepStripEndsOnScreen)
                .onChange(of: settings.niri.keepStripEndsOnScreen) {
                    controller.applyNiriStripPolicies()
                }

            SettingsCaption(
                localized: "Focusing or closing the first or last column leaves no empty space past the end of the strip."
            )

            SettingsSliderRow(
                field: .init(.niriEdgePeekPercent),
                label: String(localized: "Peripheral Vision"),
                value: Bindable(settings.niri).edgePeekPercent,
                range: 0 ... 10,
                step: 0.5,
                valueText: settings.niri.edgePeekPercent.formatted(.number.precision(.fractionLength(0 ... 1))) + "%",
                valueWidth: 56
            )
            .id("Peripheral Vision")
            .onChange(of: settings.niri.edgePeekPercent) {
                controller.updateNiriConfig(edgePeekShare: controller.edgePeekShare)
            }

            SettingsCaption(
                localized: "Keeps part of the next window in view at each strip edge that has more windows. Columns and resizes leave room for it unless a window needs more space. A share of the display’s width for horizontal strips or height for vertical strips; at 0%, peeking is off."
            )

            Toggle("Focus Clicked Windows Without Scrolling", isOn: Bindable(settings.focus).clickFocusWithoutScrolling)
                .id("Focus Clicked Windows Without Scrolling")
                .settingsField(.focusClickFocusWithoutScrolling)

            SettingsCaption(
                localized: "A left click on a partially visible window focuses it without moving the viewport. Keyboard navigation, gestures, Cmd-Tab, and the Dock still scroll windows into view. Has no effect when Center Focused Column is Always."
            )

            Toggle("Allow Overscroll", isOn: Bindable(settings.niri).allowOverscroll)
                .id("Allow Overscroll")
                .settingsField(.niriAllowOverscroll)
                .onChange(of: settings.niri.allowOverscroll) { _, _ in
                    controller.updateNiriConfig(edgeOverscroll: settings.niri.edgeOverscroll)
                }

            SettingsSliderRow(
                field: .init(.niriOverscrollVisibleStripPercent),
                label: String(localized: "Overscroll Visible Strip"),
                value: Binding(
                    get: { Double(settings.niri.overscrollVisibleStripPercent) },
                    set: { settings.niri.overscrollVisibleStripPercent = Int($0) }
                ),
                range: 1 ... 100,
                step: 1,
                valueText: "\(settings.niri.overscrollVisibleStripPercent)%",
                valueWidth: 48
            )
            .id("Overscroll Visible Strip")
            .disabled(!settings.niri.allowOverscroll)
            .onChange(of: settings.niri.overscrollVisibleStripPercent) { _, _ in
                controller.updateNiriConfig(edgeOverscroll: settings.niri.edgeOverscroll)
            }
            SettingsCaption(
                localized: "Scroll past the first or last container to expose the desktop. The visible strip is a percentage of the edge container's primary span, capped at the viewport span."
            )

            Toggle("Gaps at Screen Edges", isOn: Bindable(settings.niri).edgeGaps)
                .id("Gaps at Screen Edges")
                .settingsField(.niriEdgeGaps)
                .onChange(of: settings.niri.edgeGaps) { _, _ in
                    controller.updateMonitorGapSettings()
                }

            Toggle(
                "Stack Moved Window Into Adjacent Column",
                isOn: Bindable(settings.niri).moveWindowStacksIntoColumn
            )
            .id("Stack Moved Window Into Adjacent Column")
            .settingsField(.niriMoveWindowStacksIntoColumn)

            Toggle("Shrink Columns to Fit", isOn: Bindable(settings.niri).shrinkToFit)
                .id("Shrink Columns to Fit")
                .settingsField(.niriShrinkToFit)
                .onChange(of: settings.niri.shrinkToFit) { _, newValue in
                    controller.updateNiriConfig(shrinkToFit: newValue)
                }
            SettingsCaption(
                localized: "Keyboard resizing also resizes the other visible columns to fill the view, and visible columns that would extend past it are fitted on their own."
            )

            SingleWindowFitControls(
                label: String(localized: "Single Window"),
                field: .niriSingleWindowFit,
                fit: settings.niri.singleWindowFit,
                modes: SingleWindowFit.niriModes,
                onChange: { newValue in
                    settings.niri.singleWindowFit = newValue
                    controller.updateNiriConfig(singleWindowFit: newValue)
                }
            )
            SettingsCaption(
                localized: "How a lone window is sized: Full Screen fills the work area; Custom uses a fixed width × height; Container Primary Span keeps the configured primary span."
            )

            LabeledContent("Resize Increment") {
                HStack {
                    TextField("Resize Increment", value: Bindable(settings.niri).resizeStepPercent, format: .number)
                        .id("Resize Increment")
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 48)
                        .multilineTextAlignment(.trailing)
                    Text("%")
                        .foregroundStyle(.secondary)
                }
            }
            .settingsField(.niriResizeStepPercent)
        }
        .id("Niri Layout")

        Section("Undo and Redo") {
            if !windowTilingSettingsProbe.enabledSettings.isEmpty {
                windowTilingNote
            }

            LayoutHistoryHotkeyRow(actionId: "undo", anchor: "Undo", settings: settings, controller: controller)
                .onAppear { windowTilingSettingsProbe.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    windowTilingSettingsProbe.refresh()
                }

            LayoutHistoryHotkeyRow(actionId: "redo", anchor: "Redo", settings: settings, controller: controller)

            SettingsCaption(
                localized: "Undo takes back the last change to the windows in this workspace, such as a move, a stack, a resize or tabs, up to 20 changes. Redo puts it back."
            )
        }

        NiriKeptSizesSettingsSection(settings: settings, controller: controller)
    }
}

extension GlobalNiriSettingsSection {
    private var windowTilingNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                "macOS window tiling interferes with dragging. Turn off these settings in Desktop & Dock:",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(windowTilingSettingsProbe.enabledSettings, id: \.preferenceKey) { setting in
                Text(verbatim: "• \(setting.localizedName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Open Desktop & Dock Settings", action: windowTilingSettingsProbe.openDesktopAndDockSettings)
                .accessibilityHint("Opens macOS Desktop & Dock settings, where window tiling can be turned off.")
        }
    }
}

private struct NiriKeptSizesSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    var body: some View {
        Section("Kept Sizes") {
            Toggle("Keep Size When Pulling Out or Gathering", isOn: Bindable(settings.niri).keepSizeOnUnstack)
                .id("Keep Size When Pulling Out or Gathering")
                .settingsField(.niriKeepSizeOnUnstack)
                .onChange(of: settings.niri.keepSizeOnUnstack) {
                    controller.applyNiriStripPolicies()
                }

            SettingsCaption(
                localized: "A window moved out of a stack, or gathered into a new column, takes the size of the column it came from."
            )
        }
        .id("Kept Sizes")
    }
}
