// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

@MainActor @Observable
final class WorkspaceSettings {
    private nonisolated static let defaults = BuiltInSettingsDefaults.self

    let configurations = WorkspaceSettings.defaults.workspaceConfigurations
    let defaultLayoutType = LayoutType.niri

    func configuredNames() -> [String] {
        configurations.map(\.name)
    }

    func layoutType(for _: String) -> LayoutType {
        defaultLayoutType
    }

    func configScriptLayout(for _: String) -> ActiveLayoutKind {
        .niri
    }

    func displayName(for workspaceName: String) -> String {
        Self.displayName(for: workspaceName, in: configurations)
    }

    @inline(__always)
    func configScriptDisplayName(for workspaceName: String) -> String {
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

    @inline(__always)
    func firstInitialPlacementIndex(
        in policies: borrowing ConfigPlacementPolicies, bundleId: borrowing String?, workspaceName: borrowing String?,
        monitorId: Monitor.ID?, monitors: Span<Monitor>
    ) -> Int? {
        let configurationsCopy = configurations
        return policies.firstDestinationIndex(
            bundleId: bundleId, workspaceName: workspaceName, monitorId: monitorId,
            monitors: monitors, configurations: configurationsCopy.span
        )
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
