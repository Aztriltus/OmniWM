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

enum WindowMarkHotkeyAction: Equatable, Hashable {
    case set
    case remove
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
    case windowMark(WindowMarkHotkeyAction)

    case presentation(IPCPresentationCommand)
    case keyboardMode(IPCKeyboardModeCommand)
    case openApp(String)
    case focusNavigation(FocusNavigationAction)
    case windowMovement(WindowMovementAction)
    case column(ColumnAction)
    case sizing(SizingAction)
    case scratchpad(ScratchpadAction)
    case configFunction(Int)
    case namedKeyMode(Int)
    case runProgram([String])
    case showNotice(String)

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

    var repeatsInPrefix: Bool {
        switch self {
        case .move,
             .moveColumn,
             .windowMovement(.down),
             .windowMovement(.up),
             .sizing(.resizeContainerPrimarySpan),
             .sizing(.resizeWindowPrimarySpan),
             .sizing(.resizeWindowSecondarySpan):
            true
        default:
            false
        }
    }
}
