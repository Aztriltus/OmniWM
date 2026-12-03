// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension CommandHandler {
    static func recordsLayoutChange(_ command: HotkeyCommand) -> Bool {
        switch command {
        case .move,
             .moveColumn,
             .windowMovement:
            true
        case let .column(action):
            switch action {
            case .moveToFirst,
                 .moveToLast,
                 .moveToIndex,
                 .toggleTabbed: true
            }
        case let .sizing(action):
            action != .undo && action != .redo
        default:
            false
        }
    }

    static func layoutChangeStart(
        recording command: HotkeyCommand,
        controller: WMController
    ) -> NiriLayoutChangeStart? {
        recordsLayoutChange(command) ? controller.niriLayoutHandler.activeLayoutChangeStart() : nil
    }

    static func finishLayoutChange(_ start: borrowing NiriLayoutChangeStart?, controller: WMController) {
        guard start != nil else { return }
        controller.niriLayoutHandler.recordLayoutChange(since: start)
    }
}
