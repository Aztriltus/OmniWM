// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor @Observable
final class WorkspaceSettings {
    private nonisolated static let defaults = FixedSettings.self

    let configurations = WorkspaceSettings.defaults.workspaceConfigurations

    func configuredNames() -> [String] {
        configurations.map(\.name)
    }

    func displayName(for workspaceName: String) -> String {
        Self.displayName(for: workspaceName, in: configurations)
    }

    private static func displayName(
        for workspaceName: String,
        in configurations: borrowing [WorkspaceConfiguration]
    ) -> String {
        let span = configurations.span
        for index in span.indices where span[index].name == workspaceName {
            return span[index].effectiveDisplayName
        }
        return workspaceName
    }

}
