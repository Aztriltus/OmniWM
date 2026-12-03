// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum ColumnAction: Equatable, Hashable {
    case moveToFirst
    case moveToLast
    case moveToIndex(Int)
    case toggleTabbed
}

extension ColumnAction {
    func actionDisplayName() -> LocalizedStringResource {
        switch self {
        case .moveToFirst: LocalizedStringResource(
                "command.column.moveToFirst", defaultValue: "Move Focused Column to First Position", table: "Commands",
                bundle: .omniWM
            )
        case .moveToLast: LocalizedStringResource(
                "command.column.moveToLast", defaultValue: "Move Focused Column to Last Position", table: "Commands",
                bundle: .omniWM
            )
        case let .moveToIndex(idx): LocalizedStringResource(
                "command.column.moveToIndex", defaultValue: "Move Focused Column to Position \(idx)", table: "Commands",
                bundle: .omniWM
            )
        case .toggleTabbed: LocalizedStringResource(
                "command.column.toggleTabbed", defaultValue: "Toggle Tabbed Mode for Focused Column", table: "Commands",
                bundle: .omniWM
            )
        }
    }

    func ipcCommandName() -> IPCCommandName? {
        switch self {
        case .moveToFirst:
            .column(.moveToFirst)
        case .moveToLast:
            .column(.moveToLast)
        case .moveToIndex:
            .column(.moveToIndex)
        case .toggleTabbed:
            .column(.toggleTabbed)
        }
    }

    var compatibility: LayoutCompatibility {
        switch self {
        case .moveToFirst,
             .moveToLast,
             .moveToIndex,
             .toggleTabbed:
            .niri
        }
    }
}
