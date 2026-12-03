// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct NiriBatchRow {
    struct Assignment {
        let observed: ObservedWindowState
        let desired: DesiredWindowState
    }

    let number: Int
    let token: WindowToken
    let node: NodeId
    let column: NodeId
    let source: WorkspaceDescriptor.ID
    let destination: WorkspaceDescriptor.ID
    let slot: Int?
    let sizing: NiriContainerSizingState?
    let assignment: Assignment?
}

struct NiriBatchPlan {
    enum EditKind {
        case reorder
        case insert(activeSourceTile: Int?, clearsEmptyColumns: Bool)
    }

    struct Edit {
        let row: NiriBatchRow
        let kind: EditKind
        let insertionIndex: Int
    }

    struct Viewport {
        let workspaceId: WorkspaceDescriptor.ID
        let selected: NodeId?
        let active: Int
        let wasSingleWindow: Bool
    }

    let seq: UInt64
    let edits: [Edit]
    let viewports: [Viewport]
    let workspaceIds: Set<WorkspaceDescriptor.ID>
    let focus: FocusSessionSnapshot?
}

struct NiriBatchRefusal: Error {
    let row: Int
    let reason: String
}

@MainActor
extension NiriLayoutEngine {

}
