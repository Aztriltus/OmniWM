// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM


@MainActor
extension WMController {
    var automationRefusal: ExternalCommandResult? {
        guard isEnabled else { return .ignoredDisabled }
        guard !isOverviewOpen() else { return .ignoredOverview }
        return nil
    }

    private func monitor(of token: WindowToken) -> Monitor? {
        workspaceManager.workspace(for: token).flatMap { workspaceManager.monitor(for: $0) }
    }
}
