// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMIPC

extension WMController {
    func renameActiveWorkspace() -> ExternalCommandResult {
        guard let workspace = activeWorkspace(),
              let configuration = settings.workspaces.configurations.first(where: { $0.name == workspace.name })
        else { return .notFound }
        guard let name = WorkspaceRenamePrompt.requestName(
            currentName: configuration.displayName, rawName: workspace.name
        ) else {
            return .noChange
        }
        return setWorkspaceDisplayName(
            name.trimmingCharacters(in: .whitespacesAndNewlines),
            forWorkspaceNamed: workspace.name
        )
    }

    func setWorkspaceDisplayName(
        _ displayName: String,
        forWorkspaceNamed rawWorkspaceID: String
    ) -> ExternalCommandResult {
        var configs = settings.workspaces.configurations
        guard let index = configs.firstIndex(where: { $0.name == rawWorkspaceID }) else { return .notFound }
        let normalized: String? = displayName.isEmpty || displayName == rawWorkspaceID ? nil : displayName
        guard configs[index].displayName != normalized else { return .noChange }

        configs[index].displayName = normalized
        settings.workspaces.configurations = configs
        surfaceReconciler.noteWorldChanged()
        return .executed
    }

    func summonAnchorToken(in workspaceId: WorkspaceDescriptor.ID) -> WindowToken? {
        let token = if let focusedToken = workspaceManager.selectedManagedToken,
                       workspaceManager.entry(for: focusedToken)?.workspaceId == workspaceId
        {
            focusedToken
        } else {
            workspaceManager.lastFocusedToken(in: workspaceId)
        }
        guard let token, workspaceManager.entry(for: token)?.workspaceId == workspaceId else { return nil }
        return token
    }

    func cleanupUIOnStop() {
        niriEdgePictures.reset()
    }
}
