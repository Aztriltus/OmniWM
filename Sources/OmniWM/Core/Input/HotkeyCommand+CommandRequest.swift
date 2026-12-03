// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import OmniWMAutomation

extension HotkeyCommand {
    init?(direct request: IPCCommand) {
        switch request {
        case let .focus(command): self.init(ipc: command)
        case let .windowMovement(command): self.init(ipc: command)
        case let .column(command): self.init(ipc: command)
        case let .sizing(command): self.init(ipc: command)
        case let .dwindle(command): self.init(ipc: command)
        case let .scratchpad(command): self.init(ipc: command)
        case .toggleFloatingFocus: self = .toggleFloatingFocus
        case let .fullscreen(command): self = .fullscreen(command)
        case let .presentation(command): self = .presentation(command)
        case let .keyboardMode(command): self = .keyboardMode(command)
        case let .windowState(command): self = .windowState(command)
        case .openSettings: self = .openSettings
        case .workspace,
             .monitorFocus,
             .swapWorkspaceWithMonitor,
             .workspaceLayout: return nil
        case .raiseAllFloatingWindows: self = .raiseAllFloatingWindows
        case .rescueOffscreenWindows: self = .rescueOffscreenWindows
        }
    }

    init?(ipc command: IPCFocusCommand) {
        switch command {
        case let .spatial(ipcDirection):
            self = .focus(Direction(ipc: ipcDirection))
        case .previous:
            self = .focusNavigation(.previous)
        case .downOrLeft:
            self = .focusNavigation(.downOrLeft)
        case .upOrRight:
            self = .focusNavigation(.upOrRight)
        case let .windowInColumn(windowIndex):
            guard windowIndex >= 0 else {
                return nil
            }
            self = .focusNavigation(.windowInColumn(windowIndex))
        case .windowTop:
            self = .focusNavigation(.windowTop)
        case .windowBottom:
            self = .focusNavigation(.windowBottom)
        case .windowDownOrTop:
            self = .focusNavigation(.windowDownOrTop)
        case .windowUpOrBottom:
            self = .focusNavigation(.windowUpOrBottom)
        case .windowOrWorkspaceDown,
             .windowOrWorkspaceUp:
            return nil
        case let .column(columnIndex):
            guard let zeroBasedIndex = IPCWorkspaceCommand.zeroBasedIndex(from: columnIndex) else {
                return nil
            }
            self = .focusNavigation(.column(zeroBasedIndex))
        case .columnFirst:
            self = .focusNavigation(.columnFirst)
        case .columnLast:
            self = .focusNavigation(.columnLast)
        case .centerColumn:
            self = .focusNavigation(.centerColumn)
        case .centerVisibleColumns:
            self = .focusNavigation(.centerVisibleColumns)
        }
    }

    init?(ipc command: IPCWindowMovementCommand) {
        switch command {
        case let .spatial(ipcDirection):
            self = .move(Direction(ipc: ipcDirection))
        case .down:
            self = .windowMovement(.down)
        case .up:
            self = .windowMovement(.up)
        case .downOrToWorkspaceDown,
             .upOrToWorkspaceUp:
            return nil
        case .consumeOrExpelLeft:
            self = .windowMovement(.consumeOrExpelLeft)
        case .consumeOrExpelRight:
            self = .windowMovement(.consumeOrExpelRight)
        case .consumeIntoColumn:
            self = .windowMovement(.consumeIntoColumn)
        case .expelFromColumn:
            self = .windowMovement(.expelFromColumn)
        }
    }

    init?(ipc command: IPCColumnCommand) {
        switch command {
        case let .move(ipcDirection):
            self = .moveColumn(Direction(ipc: ipcDirection))
        case .moveToFirst:
            self = .column(.moveToFirst)
        case .moveToLast:
            self = .column(.moveToLast)
        case let .moveToIndex(columnIndex):
            guard columnIndex >= 0 else {
                return nil
            }
            self = .column(.moveToIndex(columnIndex))
        case .moveToWorkspace,
             .moveToWorkspaceUp,
             .moveToWorkspaceDown:
            return nil
        case .toggleTabbed:
            self = .column(.toggleTabbed)
        }
    }

    init(ipc command: IPCSizingCommand) {
        switch command {
        case .cycleSizeForward:
            self = .sizing(.cycleSizeForward)
        case .cycleSizeBackward:
            self = .sizing(.cycleSizeBackward)
        case .cycleWindowPrimarySpanForward:
            self = .sizing(.cycleWindowPrimarySpanForward)
        case .cycleWindowPrimarySpanBackward:
            self = .sizing(.cycleWindowPrimarySpanBackward)
        case .cycleWindowSecondarySpanForward:
            self = .sizing(.cycleWindowSecondarySpanForward)
        case .cycleWindowSecondarySpanBackward:
            self = .sizing(.cycleWindowSecondarySpanBackward)
        case .toggleContainerFullPrimarySpan:
            self = .sizing(.toggleContainerFullPrimarySpan)
        case .expandContainerToAvailablePrimarySpan:
            self = .sizing(.expandContainerToAvailablePrimarySpan)
        case .resetWindowSecondarySpan:
            self = .sizing(.resetWindowSecondarySpan)
        case let .setContainerPrimarySpan(change):
            self = .sizing(.setContainerPrimarySpan(NiriSizeChange(ipc: change)))
        case let .setWindowPrimarySpan(change):
            self = .sizing(.setWindowPrimarySpan(NiriSizeChange(ipc: change)))
        case let .setWindowSecondarySpan(change):
            self = .sizing(.setWindowSecondarySpan(NiriSizeChange(ipc: change)))
        case let .setVisibleContainers(count):
            self = .sizing(.setVisibleContainers(count))
        }
    }

    init(ipc command: IPCDwindleCommand) {
        switch command {
        case .balanceSizes:
            self = .sizing(.balanceSizes)
        case .moveToRoot:
            self = .dwindle(.moveToRoot)
        case .toggleSplit:
            self = .dwindle(.toggleSplit)
        case .swapSplit:
            self = .dwindle(.swapSplit)
        case let .resize(axis, operation):
            self = .dwindle(.resizeAlongAxis(DwindleOrientation(ipc: axis), operation == .grow))
        case let .resizeFocused(operation):
            self = .dwindle(.resizeFocusedWindow(operation == .grow))
        case let .resizeDirection(ipcDirection):
            self = .dwindle(.resizeInDirection(Direction(ipc: ipcDirection)))
        case let .preselect(ipcDirection):
            self = .dwindle(.preselect(Direction(ipc: ipcDirection)))
        case .preselectClear:
            self = .dwindle(.preselectClear)
        }
    }

    init(ipc command: IPCScratchpadCommand) {
        switch command {
        case let .assign(index):
            self = .scratchpad(.assign(index))
        case let .toggle(index):
            self = .scratchpad(.toggle(index))
        }
    }
}

extension Direction {
    init(ipc value: IPCDirection) {
        switch value {
        case .left:
            self = .left
        case .right:
            self = .right
        case .up:
            self = .up
        case .down:
            self = .down
        }
    }
}

extension DwindleOrientation {
    init(ipc axis: IPCResizeAxis) {
        switch axis {
        case .horizontal:
            self = .horizontal
        case .vertical:
            self = .vertical
        }
    }
}

extension NiriSizeChange {
    init(ipc change: IPCSizeChange) {
        switch change.kind {
        case .setFixed:
            self = .setFixed(change.value)
        case .setProportion:
            self = .setProportion(change.value)
        case .adjustFixed:
            self = .adjustFixed(change.value)
        case .adjustProportion:
            self = .adjustProportion(change.value)
        }
    }
}
