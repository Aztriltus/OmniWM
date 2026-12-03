// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import SwiftUI
import XCTest

@MainActor
final class HotkeyRecordingLifecycleTests: XCTestCase {
}

@MainActor
@Observable
private final class RecordingState {
    var target: HotkeyRecordingTarget?

    init(target: HotkeyRecordingTarget?) {
        self.target = target
    }
}

private struct RecordingFixture: View {
    @Bindable var state: RecordingState
    let bindings: [HotkeyBinding]
    let onCancel: () -> Void

    var body: some View {
        HotkeySettingsPage(subtitle: "Shortcuts") {
            Section("Commands") {
                ForEach(bindings) { binding in
                    HotkeyBindingRow(
                        binding: binding,
                        recordingTarget: $state.target,
                        failureReason: nil,
                        pausedDuringSecureInput: false,
                        onStartChordRecording: { state.target = .chord($0) },
                        onChordCaptured: { _, _ in },
                        onCancelRecording: onCancel,
                        onClearBinding: { _ in },
                        onResetBindings: { _ in },
                        onSetSide: { _, _ in }
                    )
                }
            }
        }
    }
}

private final class RecordingWindow: NSWindow {
    var onRecorderFocused: (() -> Void)?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted, responder is KeyRecorderNSView {
            let callback = onRecorderFocused
            onRecorderFocused = nil
            callback?()
        }
        return accepted
    }
}
