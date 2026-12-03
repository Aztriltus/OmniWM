// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

package struct IPCCommandForm: Sendable {
    package let name: IPCCommandName
    package let commandWords: [String]
    package let arguments: [IPCCommandArgumentKind]

    private init(
        _ name: IPCCommandName,
        words: [String]? = nil,
        arguments: [IPCCommandArgumentKind] = []
    ) {
        self.name = name
        commandWords = words ?? [name.rawValue]
        self.arguments = arguments
    }

    package static let all: [Self] = [
        .init(.focus(.spatial), arguments: [.direction]),
        .init(.focus(.previous), words: ["focus", "previous"]),
        .init(.focus(.downOrLeft), words: ["focus", "down-or-left"]),
        .init(.focus(.upOrRight), words: ["focus", "up-or-right"]),
        .init(.focus(.windowInColumn), arguments: [.windowIndex]),
        .init(.focus(.windowTop), words: ["focus-window", "top"]),
        .init(.focus(.windowBottom), words: ["focus-window", "bottom"]),
        .init(.focus(.windowDownOrTop), words: ["focus-window", "down-or-top"]),
        .init(.focus(.windowUpOrBottom), words: ["focus-window", "up-or-bottom"]),
        .init(.focus(.windowOrWorkspaceDown)),
        .init(.focus(.windowOrWorkspaceUp)),
        .init(.focus(.column), arguments: [.columnIndex]),
        .init(.focus(.columnFirst), words: ["focus-column", "first"]),
        .init(.focus(.columnLast), words: ["focus-column", "last"]),
        .init(.focus(.centerColumn)),
        .init(.focus(.centerVisibleColumns)),
        .init(.windowMovement(.spatial), arguments: [.direction]),
        .init(.windowMovement(.down)),
        .init(.windowMovement(.up)),
        .init(.windowMovement(.downOrToWorkspaceDown)),
        .init(.windowMovement(.upOrToWorkspaceUp)),
        .init(.windowMovement(.consumeOrExpelLeft)),
        .init(.windowMovement(.consumeOrExpelRight)),
        .init(.windowMovement(.consumeIntoColumn)),
        .init(.windowMovement(.expelFromColumn)),
        .init(.workspace(.switchTo), arguments: [.workspaceNumber]),
        .init(.workspace(.next), words: ["switch-workspace", "next"]),
        .init(.workspace(.previous), words: ["switch-workspace", "prev"]),
        .init(.workspace(.backAndForth), words: ["switch-workspace", "back-and-forth"]),
        .init(.workspace(.switchAnywhere), words: ["switch-workspace", "anywhere"], arguments: [.workspaceNumber]),
        .init(.workspace(.switchSlot), words: ["switch-workspace", "slot"], arguments: [.workspaceNumber]),
        .init(.workspace(.moveTo), arguments: [.workspaceNumber]),
        .init(.workspace(.moveUp), words: ["move-to-workspace", "up"]),
        .init(.workspace(.moveDown), words: ["move-to-workspace", "down"]),
        .init(
            .workspace(.moveToOnMonitor),
            words: ["move-to-workspace", "on-monitor"],
            arguments: [.workspaceNumber, .direction]
        ),
        .init(.workspace(.moveToSlot), words: ["move-to-workspace", "slot"], arguments: [.workspaceNumber]),
        .init(.workspace(.moveToMonitor), arguments: [.direction]),
        .init(.monitorFocus(.previous), words: ["focus-monitor", "prev"]),
        .init(.monitorFocus(.next), words: ["focus-monitor", "next"]),
        .init(.monitorFocus(.last), words: ["focus-monitor", "last"]),
        .init(.column(.move), arguments: [.direction]),
        .init(.column(.moveToFirst)),
        .init(.column(.moveToLast)),
        .init(.column(.moveToIndex), arguments: [.columnIndex]),
        .init(.column(.moveToWorkspace), arguments: [.workspaceNumber]),
        .init(.column(.moveToWorkspaceUp), words: ["move-column-to-workspace", "up"]),
        .init(.column(.moveToWorkspaceDown), words: ["move-column-to-workspace", "down"]),
        .init(.column(.toggleTabbed)),
        .init(.sizing(.cycleSizeForward), words: ["cycle-size", "forward"]),
        .init(.sizing(.cycleSizeBackward), words: ["cycle-size", "backward"]),
        .init(
            .sizing(.cycleWindowPrimarySpanForward),
            words: ["cycle-window-primary-span", "forward"]
        ),
        .init(
            .sizing(.cycleWindowPrimarySpanBackward),
            words: ["cycle-window-primary-span", "backward"]
        ),
        .init(
            .sizing(.cycleWindowSecondarySpanForward),
            words: ["cycle-window-secondary-span", "forward"]
        ),
        .init(
            .sizing(.cycleWindowSecondarySpanBackward),
            words: ["cycle-window-secondary-span", "backward"]
        ),
        .init(.sizing(.toggleContainerFullPrimarySpan)),
        .init(.sizing(.expandContainerToAvailablePrimarySpan)),
        .init(.sizing(.resetWindowSecondarySpan)),
        .init(.sizing(.setContainerPrimarySpan), arguments: [.sizeChange]),
        .init(.sizing(.setWindowPrimarySpan), arguments: [.sizeChange]),
        .init(.sizing(.setWindowSecondarySpan), arguments: [.sizeChange]),
        .init(.sizing(.setVisibleContainers), arguments: [.visibleContainerCount]),
        .init(.sizing(.balanceSizes)),
        .init(.swapWorkspaceWithMonitor, arguments: [.direction]),
        .init(.raiseAllFloatingWindows),
        .init(.toggleFloatingFocus),
        .init(.rescueOffscreenWindows),
        .init(.windowState(.toggleFloating)),
        .init(.windowState(.close)),
        .init(.scratchpad(.assign), words: ["scratchpad", "assign"], arguments: [.scratchpadIndex]),
        .init(.scratchpad(.toggle), words: ["scratchpad", "toggle"], arguments: [.scratchpadIndex]),
        .init(.openSettings),
        .init(.fullscreen(.managed)),
        .init(.fullscreen(.native)),
        .init(.presentation(.overview)),
        .init(.keyboardMode(.togglePause)),
        .init(.keyboardMode(.beginPrefix)),
        .init(.keyboardMode(.toggleWindowMode)),
        .init(.keyboardMode(.exit))
    ]
}
