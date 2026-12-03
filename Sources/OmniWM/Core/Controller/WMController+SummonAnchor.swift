// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMIPC

extension WMController {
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
