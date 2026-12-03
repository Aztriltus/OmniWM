// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import SwiftUI

struct HotkeySettingsView: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @Environment(SettingsNavigationModel.self) private var navigation
    @State private var recordingTarget: HotkeyRecordingTarget?
    @State private var conflictAlert: ConflictAlert?
    @State private var captureRejection: String?
    @State private var searchText: String = ""
    @State private var confirmsResetToDefaults = false
    @State private var inputMonitoringStatus = HotkeyInputMonitoringStatus(
        granted: HotkeyCenter.inputMonitoringAccessGranted()
    )

    var body: some View {
        let globalBindings = controller.hotkeys.configuration.bindings
        let presentationShortcuts = controller.presentationShortcuts()
        let groups = HotkeySettingsDisplayModel.search(
            searchText, bindings: settings.hotkeyBindings, presentationShortcuts: presentationShortcuts
        )
        let shiftedCharacters = SecureInputShortcutRisk.currentLayoutShiftedCharacters()
        HotkeySettingsPage(
            subtitle: String(
                localized: "Search commands, edit shortcuts, and review registration problems without leaving the settings window."
            )
        ) {
            Section("Controls") {
                LabeledContent("Input Monitoring") {
                    HStack(spacing: 10) {
                        Text(inputMonitoringStatus.displayText)
                            .foregroundStyle(inputMonitoringStatus == .granted ? Color.secondary : Color.orange)
                        Button("Request Permission") {
                            refreshInputMonitoringStatus(requestIfNeeded: true)
                        }
                        .id("Request Permission")
                    }
                }

                Toggle("Automatically Show Secure Input Explanation", isOn: $settings.showSecureInputExplanation)
                    .id("Automatically Show Secure Input Explanation")
                    .settingsField(.generalShowSecureInputExplanation)

                LabeledContent("Defaults") {
                    Button("Reset to Defaults", role: .destructive) {
                        confirmsResetToDefaults = true
                    }
                    .id("Reset to Defaults")
                    .settingsField(.hotkeys)
                }
            }
            .id("Controls")

            Section("Shortcuts") {
                LabeledContent("Search") {
                    HStack(spacing: 8) {
                        TextField("Command, shortcut, or scope", text: $searchText)
                            .id("Command, shortcut, or scope")
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Search hotkeys")

                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Label("Clear search", systemImage: "xmark.circle.fill")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help("Clear search")
                            .accessibilityLabel("Clear hotkey search")
                        }
                    }
                }

                SettingsCaption(localized:
                    "Click a shortcut, then press keys or an extra mouse button. A button used by Overview must be unassigned there first."
                )
                SettingsCaption(HotkeyBindingRow.secureInputTip)

                if groups.isEmpty {
                    Text("No matching hotkeys.")
                        .foregroundStyle(.secondary)
                }
            }
            .id("Shortcuts")

            ForEach(groups) { group in
                Section(group.category.localizedDisplayName) {
                    ForEach(group.bindings) { binding in
                        let isLocal = binding.command.isPresentationLocal
                        HotkeyBindingRow(
                            binding: binding,
                            recordingTarget: $recordingTarget,
                            failureReason: controller.hotkeyRegistrationFailures[binding.command],
                            pausedDuringSecureInput: !isLocal && SecureInputShortcutRisk.isPaused(
                                binding.binding,
                                shiftedCharacters: shiftedCharacters
                            ),
                            resolvedDefaultLabel: binding.binding == .presentationDefault
                                ? presentationShortcuts.label(for: binding.command) : nil,
                            shortcutNotes: presentationShortcuts.notes(for: binding, globalBindings: globalBindings),
                            onStartChordRecording: startChordRecording,
                            onChordCaptured: handleChordCaptured,
                            onCancelRecording: cancelRecording,
                            onClearBinding: clearBinding,
                            onResetBindings: resetBindings,
                            onSetSide: setSide
                        )
                    }
                }
            }
        }
        .onChange(of: navigation.route, initial: true) { _, route in
            guard route.section == .hotkeys, let id = route.itemID else { return }
            if let binding = settings.hotkeyBindings.first(where: { $0.id == id }) {
                searchText = binding.command.localizedDisplayName
            } else if let spec = ActionCatalog.spec(for: id) {
                searchText = spec.localizedTitle
            }
        }
        .onAppear {
            inputMonitoringStatus = HotkeyInputMonitoringStatus(
                granted: HotkeyCenter.inputMonitoringAccessGranted()
            )
        }
        .onChange(of: recordingTarget) { _, _ in
            syncHotkeyRecordingState()
        }
        .onDisappear {
            guard isRecordingOrDrafting else { return }
            cancelRecording()
            controller.setHotkeysEnabled(settings.hotkeysEnabled)
        }
        .modifier(HotkeyConflictAlerts(
            conflictAlert: $conflictAlert,
            captureRejection: $captureRejection,
            settings: settings,
            onReplaced: {
                controller.updateHotkeyBindings(settings.hotkeyBindings)
                cancelRecording()
            },
            onCancelled: cancelRecording
        ))
        .confirmationDialog("Reset all hotkeys?", isPresented: $confirmsResetToDefaults) {
            Button("Reset Hotkeys", role: .destructive) {
                settings.resetHotkeysToDefaults()
                controller.updateHotkeyBindings(settings.hotkeyBindings)
                cancelRecording()
            }
            .id("Reset Hotkeys")
            Button("Cancel", role: .cancel) {}
                .id("Cancel")
        } message: {
            Text("All hotkey bindings will be restored to OmniWM defaults.")
        }
    }

    private var isRecordingOrDrafting: Bool {
        recordingTarget != nil
    }
}

extension HotkeySettingsView {
    private func startChordRecording(for actionId: String) {
        recordingTarget = .chord(actionId)
    }

    private func handleChordCaptured(actionId: String, newTrigger: HotkeyTrigger) {
        handleTriggerCaptured(
            actionId: actionId,
            newTrigger: HotkeyBindingEditor.triggerKeepingSide(newTrigger, for: actionId, settings: settings)
        )
    }

    private func handleTriggerCaptured(actionId: String, newTrigger: HotkeyTrigger) {
        switch HotkeyBindingEditor.capture(newTrigger, for: actionId, settings: settings) {
        case .applied:
            controller.updateHotkeyBindings(settings.hotkeyBindings)
            cancelRecording()
        case let .conflict(alert):
            conflictAlert = alert
            cancelRecording()
        case let .rejected(message):
            captureRejection = message
            cancelRecording()
        }
    }

    private func clearBinding(actionId: String) {
        settings.clearBinding(for: actionId)
        controller.updateHotkeyBindings(settings.hotkeyBindings)
        cancelRecording()
    }

    private func resetBindings(actionId: String) {
        settings.resetBindings(for: actionId)
        controller.updateHotkeyBindings(settings.hotkeyBindings)
        cancelRecording()
    }

    private func setSide(actionId: String, side: ModifierSide) {
        guard let trigger = HotkeyBindingEditor.trigger(for: actionId, side: side, settings: settings) else { return }
        handleTriggerCaptured(actionId: actionId, newTrigger: trigger)
    }

    private func cancelRecording() {
        recordingTarget = nil
        syncHotkeyRecordingState()
    }

    @discardableResult
    private func refreshInputMonitoringStatus(requestIfNeeded: Bool) -> Bool {
        let preflightGranted = HotkeyCenter.inputMonitoringAccessGranted()
        let requestGranted: Bool
        if preflightGranted || !requestIfNeeded {
            requestGranted = false
        } else {
            requestGranted = HotkeyCenter.requestInputMonitoringAccess()
        }
        let status = HotkeySettingsDisplayModel.inputMonitoringStatus(
            preflightGranted: preflightGranted,
            requestIfNeeded: requestIfNeeded,
            requestGranted: requestGranted
        )
        inputMonitoringStatus = status
        controller.updateHotkeyBindings(settings.hotkeyBindings, force: true)
        return status == .granted
    }

    private func syncHotkeyRecordingState() {
        controller.setHotkeyRecordingActive(isRecordingOrDrafting)
    }
}
