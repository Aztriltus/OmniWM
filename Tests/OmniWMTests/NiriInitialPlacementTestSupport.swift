// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

extension WorkspaceLayoutPlan {
    func frame(for token: WindowToken) throws -> CGRect {
        try XCTUnwrap(diff.frameChanges.first(where: { $0.token == token })?.frame)
    }

    var startsNiriScroll: Bool {
        animationDirectives.contains {
            if case .startNiriScroll(workspaceId) = $0 { return workspaceId == self.workspaceId }
            return false
        }
    }
}
