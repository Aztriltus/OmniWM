// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriGatherPublicationTests: XCTestCase {

    @MainActor
    private struct Snapshot: Equatable {
        let worldSeq: UInt64
        let trace: String
        let layouts: [[[Int]]]
        let workspaces: [WorkspaceDescriptor.ID?]
        let focus: FocusSessionSnapshot
        let viewports: [WorkspaceDescriptor.ID: ViewportState]
        let engineStates: Int

        init(_ fixture: NiriGatherFixture) {
            let workspaceIds = [fixture.firstSource, fixture.secondSource, fixture.destination]
            worldSeq = fixture.manager.worldSeq
            trace = fixture.manager.reconcileTraceDump()
            layouts = workspaceIds.map(fixture.layout)
            workspaces = [1, 2, 11, 13, 14].map { fixture.manager.workspace(for: fixture.token($0)) }
            focus = fixture.manager.focusSessionSnapshot
            viewports = fixture.manager.recordedViewportStates
            engineStates = fixture.engine.states.count
        }
    }
}

private extension NiriGatherFixture {
    var firstSource: WorkspaceDescriptor.ID {
        workspace("1")
    }

    var secondSource: WorkspaceDescriptor.ID {
        workspace("2")
    }

    var destination: WorkspaceDescriptor.ID {
        workspace("3")
    }

    var monitor: Monitor {
        monitors[0]
    }

}
