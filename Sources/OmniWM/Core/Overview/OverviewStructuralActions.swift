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
        _ action: ShortcutAction,
        selectedHandle: WindowHandle
    ) -> StructuralMutationOutcome? {
        guard let wmController,
              let entry = windowFacts.visibleManagedEntry(for: selectedHandle),
              windowFacts.isStructurallyMutable(entry)
        else {
            return .unchanged
        }
        let direction: Direction
        switch action {
        case .moveLeft: direction = .left
        case .moveRight: direction = .right
        case .moveUp: direction = .up
        case .moveDown: direction = .down
        default: return nil
        }
        return wmController.niriLayoutHandler.moveWindow(handle: selectedHandle, direction: direction)
    }
}
