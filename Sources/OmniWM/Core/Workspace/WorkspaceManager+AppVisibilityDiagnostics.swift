// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct AppVisibilityWindowDiagnostics {
    let token: WindowToken
    let workspaceId: WorkspaceDescriptor.ID
    let workspaceVisible: Bool
    let mode: TrackedWindowMode
    let hiddenReason: HiddenReason?
    let isMinimized: Bool
    let isNativeWithdrawn: Bool
    let layoutReason: LayoutReason
    let nativeFullscreenTransition: WorkspaceNativeFullscreenTransition?
}

enum AppVisibilityProjectionEngineDiagnostics {
    case notInstalled
    case noWorkspaceState(excludedCount: Int, missingCount: Int, unexpectedCount: Int)
    case state(excludedCount: Int, missingCount: Int, unexpectedCount: Int)
}

@MainActor
extension WorkspaceManager {

}

extension AppVisibilityProjectionEngineDiagnostics {
    fileprivate var hasExclusions: Bool {
        switch self {
        case .notInstalled:
            false
        case let .noWorkspaceState(excludedCount, _, _),
             let .state(excludedCount, _, _):
            excludedCount > 0
        }
    }
}
