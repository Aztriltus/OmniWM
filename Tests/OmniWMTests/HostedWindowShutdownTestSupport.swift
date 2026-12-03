// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM

actor HostedShutdownRetirementGate {
    private let entered: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false

    init(entered: @escaping @Sendable () -> Void) {
        self.entered = entered
    }

    func hold() async {
        guard !released else { return }
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            entered()
        }
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

extension ShellWidgetPackage {
    func gateHostedRetirement(_ gate: HostedShutdownRetirementGate) -> Bool {
        guard providerReconciliation == nil else { return false }
        providerReconciliation = Task {
            await gate.hold()
            providerReconciliation = nil
        }
        return true
    }
}

