// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

struct PhysicalHotkeyTrigger: Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32
    let isRepeat: Bool
}

struct HotkeyInvocation: Equatable, Sendable {
    let command: HotkeyCommand
    let trigger: PhysicalHotkeyTrigger?

    init(command: HotkeyCommand, trigger: PhysicalHotkeyTrigger? = nil) {
        self.command = command
        self.trigger = trigger
    }
}

enum HotkeyCommand: Equatable, Hashable {
    case focus(Direction)
    case move(Direction)
    case fullscreen(IPCFullscreenCommand)
    case moveColumn(Direction)

    case overviewShortcut(OverviewShortcut)

    case raiseAllFloatingWindows
    case toggleFloatingFocus
    case rescueOffscreenWindows
    case windowState(IPCWindowStateCommand)

    case openSettings

    case presentation(IPCPresentationCommand)
    case focusNavigation(FocusNavigationAction)
    case windowMovement(WindowMovementAction)
    case column(ColumnAction)
    case sizing(SizingAction)

    var isPresentationLocal: Bool {
        switch self {
        case .overviewShortcut: true
        default: false
        }
    }

    var displayName: String {
        ActionCatalog.title(for: self) ?? String(describing: self)
    }

    var localizedDisplayName: String {
        ActionCatalog.localizedTitle(for: self) ?? displayName
    }
}
