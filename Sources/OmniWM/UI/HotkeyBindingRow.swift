// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import SwiftUI

enum HotkeyRecordingTarget: Equatable {
    case chord(String)
}

struct HotkeyBindingRow: View {
    let binding: HotkeyBinding
    @Binding var recordingTarget: HotkeyRecordingTarget?
    let failureReason: HotkeyRegistrationFailureReason?
    let pausedDuringSecureInput: Bool
    var resolvedDefaultLabel: String?
    var shortcutNotes: [String] = []
    let onStartChordRecording: (String) -> Void
    let onChordCaptured: (String, HotkeyTrigger) -> Void
    let onCancelRecording: () -> Void
    let onClearBinding: (String) -> Void
    let onResetBindings: (String) -> Void
    let onSetSide: (String, ModifierSide) -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if let failureReason {
                    Label("Registration issue", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.orange)
                        .help(failureMessage(for: failureReason))
                        .accessibilityLabel("Registration issue")
                        .accessibilityValue(failureMessage(for: failureReason))
                }

                HotkeyBindingControl(
                    binding: displayedTrigger,
                    resolvedDefaultLabel: resolvedDefaultLabel,
                    commandName: binding.command.localizedDisplayName,
                    isRecordingChord: recordingTarget == .chord(binding.id),
                    isPresentationLocal: binding.command.isPresentationLocal,
                    onStartChordRecording: {
                        onStartChordRecording(binding.id)
                    },
                    onCaptured: { newBinding in
                        onChordCaptured(binding.id, newBinding)
                    },
                    onCancel: {
                        onCancelRecording()
                    },
                    onRemove: {
                        onClearBinding(binding.id)
                    },
                    onSetSide: { side in
                        onSetSide(binding.id, side)
                    }
                )
                .settingsField(.hotkeys, row: binding.id, leaf: "binding")

                ResetIconButton(title: String(localized: "Reset \(binding.command.localizedDisplayName) to default")) {
                    recordingTarget = nil
                    onResetBindings(binding.id)
                }
                .settingsField(.hotkeys, row: binding.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(binding.command.localizedDisplayName)
                    .font(.body)

                HStack(spacing: 6) {
                    HotkeyScopeText(scope: scope)

                    if pausedDuringSecureInput {
                        Label("Paused during Secure Input", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .help(Self.secureInputTip)
                    }

                    if let failureReason {
                        Text(failureMessage(for: failureReason))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ForEach(shortcutNotes, id: \.self) { note in
                    Label(note, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityValue(accessibilityValue)
        .onDisappear {
            guard recordingTarget == .chord(binding.id) else { return }
            onCancelRecording()
        }
    }

    private var displayedTrigger: HotkeyTrigger {
        guard binding.binding == .presentationDefault,
              let shortcut = ActionCatalog.spec(for: binding.command)?.defaultBinding
        else { return binding.binding }
        return .chord(shortcut)
    }

    private var scope: String {
        binding.category.localizedDisplayName
    }

    private var accessibilityValue: String {
        var parts = [
            String(localized: "Shortcut \(HotkeySettingsDisplayModel.humanReadableString(for: displayedTrigger))"),
            String(localized: "Scope \(scope)")
        ]
        if pausedDuringSecureInput {
            parts.append(String(localized: "Paused during Secure Input"))
        }
        if let failureReason {
            parts.append(failureMessage(for: failureReason))
        }
        parts += shortcutNotes
        return parts.joined(separator: ", ")
    }

    static var secureInputTip: String {
        String(
            localized: "Shortcuts marked “Paused during Secure Input” stop working while another app uses Secure Input. Add Control or Command to keep them working."
        )
    }

    private func failureMessage(for reason: HotkeyRegistrationFailureReason) -> String {
        switch reason {
        case .duplicateBinding:
            return String(
                localized: "Failed to register: this key combination is already assigned to another OmniWM command"
            )
        case .systemReserved:
            return String(localized: "Failed to register: this key combination may be reserved by the system")
        case .requiresInputMonitoring:
            return String(localized: "Left/Right-specific shortcuts need Input Monitoring permission to work")
        }
    }
}

private struct HotkeyScopeText: View {
    let scope: String

    var body: some View {
        Text("Scope: \(scope)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.10), in: Capsule())
    }
}

private struct HotkeyBindingControl: View {
    let binding: HotkeyTrigger
    let resolvedDefaultLabel: String?
    let commandName: String
    let isRecordingChord: Bool
    let isPresentationLocal: Bool
    let onStartChordRecording: () -> Void
    let onCaptured: (HotkeyTrigger) -> Void
    let onCancel: () -> Void
    let onRemove: () -> Void
    let onSetSide: (ModifierSide) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if isRecordingChord {
                KeyRecorderView(
                    accessibilityLabel: String(localized: "Recording hotkey for \(commandName)"),
                    allowsBareKeys: isPresentationLocal,
                    allowsMouseButtons: !isPresentationLocal,
                    onCapture: onCaptured,
                    onCancel: onCancel
                )
                .frame(minWidth: 180, idealWidth: 210, minHeight: 34)
                .accessibilityHint("Press Escape to cancel recording")
            } else {
                HStack(spacing: 6) {
                    Button {
                        onStartChordRecording()
                    } label: {
                        Text(displayString)
                            .font(.body)
                            .lineLimit(1)
                            .frame(minWidth: 112, alignment: .center)
                    }
                    .buttonStyle(.bordered)
                    .help(
                        String(localized: "Change hotkey for \(commandName). Current shortcut: \(humanReadableString)")
                    )
                    .accessibilityLabel(String(localized: "Change hotkey for \(commandName)"))
                    .accessibilityValue(humanReadableString)
                }

                if !binding.isUnassigned {
                    Button {
                        onRemove()
                    } label: {
                        Label(String(localized: "Clear hotkey for \(commandName)"), systemImage: "xmark.circle")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear this hotkey")
                    .accessibilityLabel(String(localized: "Clear hotkey for \(commandName)"))
                }

                if !isPresentationLocal, let chord = binding.chordBinding, chord.modifiers != 0 {
                    Picker(
                        "Modifier side",
                        selection: Binding(get: { chord.side }, set: { onSetSide($0) })
                    ) {
                        Text("Either").tag(ModifierSide.either)
                        Text("Left").tag(ModifierSide.left)
                        Text("Right").tag(ModifierSide.right)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .help("Restrict this shortcut to the left or right side of its modifier keys")
                    .accessibilityLabel(String(localized: "Modifier side for \(commandName)"))
                    .accessibilityValue(sideAccessibilityValue(chord.side))
                }
            }
        }
    }

    private func sideAccessibilityValue(_ side: ModifierSide) -> String {
        switch side {
        case .either: String(localized: "Either side")
        case .left: String(localized: "Left side")
        case .right: String(localized: "Right side")
        }
    }

    private var displayString: String {
        if let resolvedDefaultLabel, !resolvedDefaultLabel.isEmpty { return resolvedDefaultLabel }
        return HotkeySettingsDisplayModel.displayString(for: binding)
    }

    private var humanReadableString: String {
        HotkeySettingsDisplayModel.humanReadableString(for: binding)
    }
}
