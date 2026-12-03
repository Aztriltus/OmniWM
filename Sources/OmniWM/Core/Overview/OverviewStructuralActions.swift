// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewStructuralActions {
    private(set) weak var wmController: WMController?
    let windowFacts: OverviewWindowFacts

    init(wmController: WMController, windowFacts: OverviewWindowFacts) {
        self.wmController = wmController
        self.windowFacts = windowFacts
    }

    func performStructuralHotkey(
        _ command: HotkeyCommand,
        selectedHandle: WindowHandle
    ) -> StructuralMutationOutcome? {
        guard let wmController,
              let entry = windowFacts.visibleManagedEntry(for: selectedHandle),
              windowFacts.isStructurallyMutable(entry)
        else {
            return .unchanged
        }
        let workspaceId = entry.workspaceId
        let isNiri = wmController.workspaceManager.activeLayoutKind(for: workspaceId) == .niri

        switch command {
        case let .move(direction):
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveWindow(
                handle: selectedHandle,
                direction: direction
            )
        case let .moveColumn(direction):
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveColumn(
                containing: selectedHandle,
                direction: direction
            )
        case let .windowMovement(action):
            return performWindowMovement(
                action,
                selectedHandle: selectedHandle,
                isNiri: isNiri,
                wmController: wmController
            )
        case let .column(action):
            return performColumn(action, selectedHandle: selectedHandle, isNiri: isNiri, wmController: wmController)
        default:
            return nil
        }
    }

    static func isStructuralHotkey(_ command: HotkeyCommand) -> Bool {
        switch command {
        case .move,
             .windowMovement(.down),
             .windowMovement(.up),
             .windowMovement(.consumeIntoColumn),
             .windowMovement(.expelFromColumn),
             .moveColumn,
             .column(.moveToFirst),
             .column(.moveToLast),
             .column(.moveToIndex):
            true
        default:
            false
        }
    }
}

extension OverviewStructuralActions {
    private func performWindowMovement(
        _ action: WindowMovementAction,
        selectedHandle: WindowHandle,
        isNiri: Bool,
        wmController: WMController
    ) -> StructuralMutationOutcome? {
        switch action {
        case .down:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveWindowWithinContainer(
                handle: selectedHandle,
                direction: .down
            )
        case .up:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveWindowWithinContainer(
                handle: selectedHandle,
                direction: .up
            )
        case .consumeIntoColumn:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.consumeWindowIntoColumn(containing: selectedHandle)
        case .expelFromColumn:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.expelWindowFromColumn(containing: selectedHandle)
        default: return nil
        }
    }

    private func performColumn(
        _ action: ColumnAction,
        selectedHandle: WindowHandle,
        isNiri: Bool,
        wmController: WMController
    ) -> StructuralMutationOutcome? {
        switch action {
        case .moveToFirst:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveColumnToFirst(containing: selectedHandle)
        case .moveToLast:
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveColumnToLast(containing: selectedHandle)
        case let .moveToIndex(index):
            guard isNiri else { return .unchanged }
            return wmController.niriLayoutHandler.moveColumn(
                containing: selectedHandle,
                toOneBasedIndex: index
            )
        default: return nil
        }
    }
}
