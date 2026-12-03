// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

@MainActor @Observable
final class WorkspaceSettings {
    private nonisolated static let defaults = BuiltInSettingsDefaults.self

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

    func rawName(matchingPlacementDisplayName displayName: borrowing String) -> String? {
        let configurationsArray = configurations
        let configurations = configurationsArray.span
        let requested = displayName.utf8
        var matchingIndex: Int?
        for index in configurations.indices
            where configurations[index].effectiveDisplayName.utf8.elementsEqual(requested)
        {
            if matchingIndex != nil { return nil }
            matchingIndex = index
        }
        guard let matchingIndex else { return nil }
        return configurations[matchingIndex].name
    }
}
